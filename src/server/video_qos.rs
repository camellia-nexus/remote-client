use super::video_service::VideoSource;
use scrap::codec::{fps_bitrate_scale, BR_BALANCED, BR_BEST};
use std::{
    collections::{HashMap, VecDeque},
    time::{Duration, Instant},
};

pub const MIN_FPS: u32 = 1;
pub const MAX_FPS: u32 = 120;
const FIRST_FPS: u32 = 24;
const UPDATE_INTERVAL: Duration = Duration::from_millis(250);
const RECOVERY_WINDOW: Duration = Duration::from_secs(2);
const QUALITY_STEP_INTERVAL: Duration = Duration::from_secs(1);
const FPS_STEP_INTERVAL: Duration = Duration::from_secs(2);
const RTT_HISTORY: Duration = Duration::from_secs(30);
const FEEDBACK_AGE: Duration = Duration::from_secs(3);
const DECODER_CAP_AGE: Duration = Duration::from_secs(5);
const MAX_RTT_SAMPLES: usize = 32;
const MIN_RATIO: f32 = 0.12;
const ACTIVE_FPS: [u32; 11] = [1, 4, 8, 12, 15, 24, 30, 45, 60, 90, 120];

#[derive(Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Debug)]
enum Pressure {
    #[default]
    Unknown,
    Healthy,
    Moderate,
    Severe,
}

#[derive(Default)]
struct LinkFeedback {
    replies: VecDeque<(Instant, Duration)>,
    stalled: bool,
}

impl LinkFeedback {
    fn reply(&mut self, now: Instant, rtt: Duration) {
        self.stalled = false;
        while self
            .replies
            .front()
            .is_some_and(|(at, _)| now.duration_since(*at) > RTT_HISTORY)
        {
            self.replies.pop_front();
        }
        if self.replies.len() == MAX_RTT_SAMPLES {
            self.replies.pop_front();
        }
        self.replies.push_back((now, rtt));
    }

    fn pressure(&self, now: Instant) -> Pressure {
        if self.stalled {
            return Pressure::Severe;
        }
        let Some((at, latest)) = self.replies.back() else {
            return Pressure::Unknown;
        };
        if now.duration_since(*at) > FEEDBACK_AGE || self.replies.len() < 2 {
            return Pressure::Unknown;
        }
        let baseline = self
            .replies
            .iter()
            .filter(|(at, _)| now.duration_since(*at) <= RTT_HISTORY)
            .map(|(_, rtt)| *rtt)
            .min()
            .unwrap_or(*latest);
        let excess = latest.saturating_sub(baseline);
        let previous = self.replies[self.replies.len() - 2].1;
        let previous_excess = previous.saturating_sub(baseline);
        // One delayed reply can be an encoder, OS, or network scheduling spike.
        // Use two independently completed probes unless the outstanding probe stalls.
        if excess >= Duration::from_millis(180) && previous_excess >= Duration::from_millis(80) {
            Pressure::Severe
        } else if excess >= Duration::from_millis(45)
            && previous_excess >= Duration::from_millis(35)
        {
            Pressure::Moderate
        } else if excess <= Duration::from_millis(20) {
            Pressure::Healthy
        } else {
            Pressure::Unknown
        }
    }
}

#[derive(Default)]
struct Viewer {
    link: LinkFeedback,
    decoder_cap: Option<(Instant, u32)>,
    send_queue: HashMap<(VideoSource, usize), (Instant, Duration)>,
    record: bool,
}

#[derive(Default)]
pub struct VideoQoS {
    viewers: HashMap<i32, Viewer>,
    targets: HashMap<(VideoSource, usize), u32>,
}

#[derive(Clone, Copy)]
pub struct Feedback {
    link: Pressure,
    decoder_cap: u32,
}

impl VideoQoS {
    pub fn on_connection_open(&mut self, id: i32) {
        self.viewers.insert(id, Viewer::default());
    }

    pub fn on_connection_close(&mut self, id: i32) {
        self.viewers.remove(&id);
    }

    pub fn user_record(&mut self, id: i32, record: bool) {
        if let Some(viewer) = self.viewers.get_mut(&id) {
            viewer.record = record;
        }
    }

    pub fn record(&self, subscribers: &[i32]) -> bool {
        subscribers
            .iter()
            .any(|id| self.viewers.get(id).is_some_and(|viewer| viewer.record))
    }

    pub fn user_auto_adjust_fps(&mut self, id: i32, fps: u32) {
        if let Some(viewer) = self.viewers.get_mut(&id) {
            if fps == 0 {
                viewer.decoder_cap = None;
            } else if fps <= MAX_FPS {
                viewer.decoder_cap = Some((Instant::now(), fps));
            }
        }
    }

    pub fn probe_reply(&mut self, id: i32, now: Instant, rtt: Duration) {
        if let Some(viewer) = self.viewers.get_mut(&id) {
            viewer.link.reply(now, rtt);
        }
    }

    pub fn probe_stalled(&mut self, id: i32) {
        if let Some(viewer) = self.viewers.get_mut(&id) {
            viewer.link.stalled = true;
        }
    }

    pub fn observe_send_queue(&mut self, id: i32, source: (VideoSource, usize), queued: Duration) {
        if let Some(viewer) = self.viewers.get_mut(&id) {
            viewer.send_queue.insert(source, (Instant::now(), queued));
        }
    }

    pub fn feedback(
        &self,
        now: Instant,
        source: (VideoSource, usize),
        subscribers: impl IntoIterator<Item = i32>,
    ) -> Feedback {
        let mut link = None;
        let mut decoder_cap = MAX_FPS;
        for id in subscribers {
            let Some(viewer) = self.viewers.get(&id) else {
                continue;
            };
            let mut pressure = viewer.link.pressure(now);
            if let Some((at, age)) = viewer.send_queue.get(&source) {
                if now.duration_since(*at) <= FEEDBACK_AGE {
                    if *age >= Duration::from_millis(120) {
                        pressure = Pressure::Severe;
                    } else if *age >= Duration::from_millis(45) {
                        pressure = pressure.max(Pressure::Moderate);
                    }
                }
            }
            // Missing feedback from a participant must prevent an upgrade.
            link = Some(match (link, pressure) {
                (Some(Pressure::Healthy), Pressure::Unknown)
                | (Some(Pressure::Unknown), Pressure::Healthy) => Pressure::Unknown,
                (Some(current), sample) => current.max(sample),
                (None, sample) => sample,
            });
            if let Some((at, fps)) = viewer.decoder_cap {
                if now.duration_since(at) <= DECODER_CAP_AGE {
                    decoder_cap = decoder_cap.min(fps);
                }
            }
        }
        Feedback {
            link: link.unwrap_or_default(),
            decoder_cap,
        }
    }

    pub fn store_target(&mut self, source: (VideoSource, usize), bitrate_kbps: u32) {
        self.targets.insert(source, bitrate_kbps);
    }

    pub fn remove_source(&mut self, source: (VideoSource, usize)) {
        self.targets.remove(&source);
        for viewer in self.viewers.values_mut() {
            viewer.send_queue.remove(&source);
        }
    }

    pub fn target_kbps(&self, source: VideoSource, displays: &[usize]) -> u32 {
        displays
            .iter()
            .filter_map(|&display| self.targets.get(&(source, display)))
            .copied()
            .fold(0, u32::saturating_add)
    }
}

#[derive(Clone, Copy, Debug)]
pub struct VideoTarget {
    pub fps: u32,
    quality: f32,
}

impl VideoTarget {
    pub fn frame_period(self) -> Duration {
        Duration::from_secs_f32(1.0 / self.fps as f32)
    }

    pub fn encoder_ratio(self) -> f32 {
        self.quality * fps_bitrate_scale(self.fps)
    }
}

/// A display owns its tuning state. The registry above only shares observations.
pub struct VideoController {
    target: VideoTarget,
    next_update: Instant,
    last_quality_change: Instant,
    last_fps_change: Instant,
    healthy_since: Option<Instant>,
    pressure_windows: u8,
    moving_windows: u8,
    quiet_windows: u8,
    motion: bool,
    encode_count: u32,
    encode_time: Duration,
    smoothed_encode_time: Duration,
    motion_samples: u32,
    recovery_peak: f32,
    last_keyframe_recovery: Option<Instant>,
}

impl VideoController {
    pub fn new(now: Instant) -> Self {
        Self {
            target: VideoTarget {
                fps: FIRST_FPS,
                quality: BR_BALANCED,
            },
            next_update: now + UPDATE_INTERVAL,
            last_quality_change: now,
            last_fps_change: now,
            healthy_since: None,
            pressure_windows: 0,
            moving_windows: 0,
            quiet_windows: 0,
            motion: false,
            encode_count: 0,
            encode_time: Duration::ZERO,
            smoothed_encode_time: Duration::ZERO,
            motion_samples: 0,
            recovery_peak: BR_BALANCED,
            last_keyframe_recovery: None,
        }
    }

    pub fn start_keyframe_recovery(&mut self, now: Instant) -> bool {
        if self
            .last_keyframe_recovery
            .is_some_and(|last| now.duration_since(last) < Duration::from_secs(2))
        {
            return false;
        }
        self.last_keyframe_recovery = Some(now);
        true
    }

    pub fn resume(&mut self, now: Instant) {
        if now.saturating_duration_since(self.next_update) > Duration::from_secs(10) {
            *self = Self::new(now);
        }
    }

    pub fn target(&self) -> VideoTarget {
        self.target
    }

    pub fn ready(&self, now: Instant) -> bool {
        now >= self.next_update
    }

    pub fn observe_encode(&mut self, elapsed: Duration, changed: bool) {
        self.encode_count += 1;
        self.encode_time += elapsed;
        self.motion_samples += u32::from(changed);
    }

    pub fn can_refine_still(&self) -> bool {
        self.healthy_since.is_some()
    }

    pub fn update(&mut self, now: Instant, feedback: Feedback) -> VideoTarget {
        if !self.ready(now) {
            return self.target;
        }
        self.next_update = now + UPDATE_INTERVAL;
        if std::mem::take(&mut self.motion_samples) >= 2 {
            self.moving_windows = self.moving_windows.saturating_add(1);
            self.quiet_windows = 0;
            if self.moving_windows >= 2 {
                self.motion = true;
            }
        } else {
            self.moving_windows = 0;
            self.quiet_windows = self.quiet_windows.saturating_add(1);
            if self.quiet_windows >= 4 {
                self.motion = false;
            }
        }

        let encode_count = std::mem::take(&mut self.encode_count);
        let mean_encode = std::mem::take(&mut self.encode_time)
            .checked_div(encode_count)
            .unwrap_or_default();
        if !mean_encode.is_zero() {
            self.smoothed_encode_time = if self.smoothed_encode_time.is_zero() {
                mean_encode
            } else {
                self.smoothed_encode_time.mul_f64(0.65) + mean_encode.mul_f64(0.35)
            };
        }
        let encode_cap = if self.smoothed_encode_time.is_zero() {
            MAX_FPS
        } else {
            (0.8 / self.smoothed_encode_time.as_secs_f64()) as u32
        };
        let maximum_fps = feedback.decoder_cap.min(encode_cap).clamp(MIN_FPS, MAX_FPS);
        let limited = self.target.fps > maximum_fps;
        let overloaded = feedback.link >= Pressure::Moderate || limited;
        if overloaded {
            self.healthy_since = None;
            self.pressure_windows = self.pressure_windows.saturating_add(1);
        } else {
            self.pressure_windows = 0;
            if feedback.link == Pressure::Healthy {
                self.healthy_since.get_or_insert(now);
            } else {
                self.healthy_since = None;
            }
        }

        let can_change_quality =
            now.duration_since(self.last_quality_change) >= QUALITY_STEP_INTERVAL;
        let severe = feedback.link == Pressure::Severe;
        if severe || self.pressure_windows >= 2 {
            // Device pressure primarily needs fewer frames. Network pressure
            // first reduces bytes and only then lowers the capture cadence.
            if feedback.link >= Pressure::Moderate && can_change_quality {
                let factor = if severe { 0.72 } else { 0.88 };
                self.recovery_peak = self.recovery_peak.max(self.target.quality);
                self.target.quality = (self.target.quality * factor).max(MIN_RATIO);
                self.last_quality_change = now;
            }
            if (limited || severe || self.target.quality <= 0.30)
                && now.duration_since(self.last_fps_change) >= UPDATE_INTERVAL * 2
            {
                let next_lower = ACTIVE_FPS
                    .iter()
                    .copied()
                    .rfind(|&fps| fps < self.target.fps && fps <= maximum_fps)
                    .unwrap_or(MIN_FPS);
                if next_lower < self.target.fps {
                    self.target.fps = next_lower;
                    self.last_fps_change = now;
                }
            }
            return self.target;
        }
        if self
            .healthy_since
            .is_none_or(|since| now.duration_since(since) < RECOVERY_WINDOW)
        {
            return self.target;
        }

        // Recover within the last sustainable range before exploring a higher
        // setting. Increase one dimension per decision to avoid coupled probes.
        let quality_limit = if self.motion { BR_BALANCED } else { BR_BEST };
        let demand_fps = if self.motion { MAX_FPS } else { 30 };
        let fps_cap = maximum_fps.min(demand_fps);
        let can_change_fps = now.duration_since(self.last_fps_change) >= FPS_STEP_INTERVAL;
        if can_change_fps && self.quiet_windows >= 8 && self.target.fps > fps_cap {
            self.target.fps = fps_cap;
            self.last_fps_change = now;
            self.healthy_since = Some(now);
            return self.target;
        }
        if can_change_fps && (self.motion || self.target.quality >= BR_BALANCED) {
            if let Some(next_fps) = ACTIVE_FPS
                .iter()
                .copied()
                .find(|&fps| fps > self.target.fps && fps <= fps_cap)
            {
                self.target.fps = next_fps;
                self.last_fps_change = now;
                self.healthy_since = Some(now);
                return self.target;
            }
        }
        if can_change_quality && self.target.quality < quality_limit && encode_count > 0 {
            let step = if self.target.quality < self.recovery_peak {
                0.10
            } else {
                0.05
            };
            self.target.quality = (self.target.quality * (1.0 + step)).min(quality_limit);
            self.last_quality_change = now;
            self.healthy_since = Some(now);
        }
        self.target
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stable_long_path_and_an_isolated_spike_do_not_reduce_quality() {
        let start = Instant::now();
        let mut link = LinkFeedback::default();
        link.reply(start, Duration::from_millis(180));
        link.reply(start + Duration::from_secs(1), Duration::from_millis(180));
        assert_eq!(
            link.pressure(start + Duration::from_secs(1)),
            Pressure::Healthy
        );
        link.reply(start + Duration::from_secs(2), Duration::from_millis(600));
        assert_eq!(
            link.pressure(start + Duration::from_secs(2)),
            Pressure::Unknown
        );
        link.stalled = true;
        assert_eq!(
            link.pressure(start + Duration::from_secs(3)),
            Pressure::Severe
        );
        link.reply(start + Duration::from_secs(4), Duration::from_millis(180));
        assert_eq!(
            link.pressure(start + Duration::from_secs(4)),
            Pressure::Healthy
        );
    }

    #[test]
    fn overload_cuts_bitrate_then_recovery_waits_for_stable_feedback() {
        let start = Instant::now();
        let mut controller = VideoController::new(start);
        let pressure = Feedback {
            link: Pressure::Severe,
            decoder_cap: MAX_FPS,
        };
        let healthy = Feedback {
            link: Pressure::Healthy,
            decoder_cap: MAX_FPS,
        };
        let cut = controller.update(start + Duration::from_secs(1), pressure);
        assert!(cut.quality < BR_BALANCED);
        for tick in 5..13 {
            controller.observe_encode(Duration::from_millis(2), true);
            let target = controller.update(start + UPDATE_INTERVAL * tick, healthy);
            assert_eq!(target.quality, cut.quality);
            assert_eq!(target.fps, cut.fps);
        }
        controller.observe_encode(Duration::from_millis(2), true);
        let recovered = controller.update(start + UPDATE_INTERVAL * 13, healthy);
        assert!(recovered.quality > cut.quality || recovered.fps > cut.fps);
    }

    #[test]
    fn a_slow_decoder_reduces_cadence_without_reducing_detail_target() {
        let start = Instant::now();
        let mut controller = VideoController::new(start);
        let feedback = Feedback {
            link: Pressure::Healthy,
            decoder_cap: 8,
        };
        assert_eq!(
            controller.update(start + UPDATE_INTERVAL, feedback).fps,
            FIRST_FPS
        );
        let target = controller.update(start + UPDATE_INTERVAL * 2, feedback);
        assert_eq!(target.fps, 8);
        assert_eq!(target.quality, BR_BALANCED);
    }
}
