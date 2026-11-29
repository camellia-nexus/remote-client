use super::*;

const TICK: Duration = Duration::from_millis(5);
const SECOND: u32 = 200;
const DISPLAY: (VideoSource, usize) = (VideoSource::Monitor, 0);

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Scenario {
    LanMotion,
    LongRttWithSpike,
    RepeatedJitter,
    BriefOutage,
    BandwidthCollapse,
    StillAfterScroll,
    DecoderCap,
    EncoderThermalLimit,
    SlowObserverLeaves,
    ClosedLoopCollapse,
    ClosedLoopCompeting,
    RouteLatencyStep,
    RouteLatencyWithBacklog,
    RisingPathQueue,
    StableRttWithoutWriteFeedback,
    BurstAndProbeReordering,
}

impl Scenario {
    fn recovery_at(self) -> Option<u32> {
        match self {
            Self::BriefOutage => Some(10),
            Self::BandwidthCollapse
            | Self::DecoderCap
            | Self::EncoderThermalLimit
            | Self::SlowObserverLeaves
            | Self::ClosedLoopCollapse
            | Self::ClosedLoopCompeting => Some(20),
            Self::RouteLatencyStep
            | Self::RouteLatencyWithBacklog
            | Self::RisingPathQueue
            | Self::StableRttWithoutWriteFeedback => Some(26),
            _ => None,
        }
    }
}

#[derive(Default)]
struct LinkModel {
    queued_mbit: f64,
    overflow_mbit: f64,
    samples_ms: Vec<u64>,
}

impl LinkModel {
    fn sample(&mut self, target: VideoTarget, capacity_mbit: f64) -> u64 {
        // A fluid model with a 180 ms buffer. Overflow measures excess demand
        // before packet delivery and video reference dependencies are modeled.
        let offered_mbit = 6.0 * f64::from(target.encoder_ratio());
        let queued =
            (self.queued_mbit + (offered_mbit - capacity_mbit) * TICK.as_secs_f64()).max(0.0);
        self.queued_mbit = queued.min(capacity_mbit * 0.180);
        self.overflow_mbit += queued - self.queued_mbit;
        let ms = (self.queued_mbit / capacity_mbit * 1000.0).round() as u64;
        self.samples_ms.push(ms);
        ms
    }

    fn p95_ms(&mut self) -> Option<u64> {
        self.samples_ms.sort_unstable();
        let count = self.samples_ms.len();
        let rank = (count * 95).div_ceil(100);
        rank.checked_sub(1).map(|i| self.samples_ms[i])
    }
}

fn replay(scenario: Scenario) {
    let start = Instant::now();
    let mut controller = VideoController::new(start);
    let mut qos = VideoQoS::default();
    qos.on_connection_open(1);
    if scenario == Scenario::SlowObserverLeaves {
        qos.on_connection_open(2);
    }
    let mut next_capture = start;
    let mut changes = (0, 0);
    let mut lowest = controller.target();
    let mut first_24 = None;
    let mut snapshots = Vec::new();
    let mut target = controller.target();
    let mut link_model = LinkModel::default();
    for tick in 0..=60 * SECOND {
        let now = start + TICK * tick;
        let second = tick / SECOND;
        let limited = (8..20).contains(&second);
        let outage = scenario == Scenario::BriefOutage && (8..10).contains(&second);
        let collapse = scenario == Scenario::BandwidthCollapse && limited;
        let slow_observer = scenario == Scenario::SlowObserverLeaves && second < 20;
        let changed_path = (8..26).contains(&second);
        let capacity = match scenario {
            Scenario::ClosedLoopCollapse => Some(if limited { 1.3 } else { 16.0 }),
            Scenario::ClosedLoopCompeting => Some(if second < 8 {
                12.0
            } else if limited {
                3.5
            } else if (second / 5).is_multiple_of(2) {
                6.0
            } else {
                4.0
            }),
            _ => None,
        };
        let queue_ms = capacity.map_or(0, |capacity| link_model.sample(target, capacity));
        if tick.is_multiple_of(SECOND) {
            let rtt_ms = match scenario {
                Scenario::LongRttWithSpike if second == 8 => 590,
                Scenario::LongRttWithSpike => 180 + second as u64 % 7,
                Scenario::RepeatedJitter => [60, 84, 57, 91, 63][second as usize % 5],
                Scenario::BandwidthCollapse if collapse => 260,
                Scenario::RouteLatencyStep
                | Scenario::RouteLatencyWithBacklog
                | Scenario::StableRttWithoutWriteFeedback
                    if changed_path =>
                {
                    235 + u64::from(second % 7)
                }
                Scenario::RisingPathQueue if changed_path => {
                    35 + u64::from((second - 7).min(10)) * 25
                }
                Scenario::BurstAndProbeReordering => {
                    [35, 330, 39, 75, 240, 37, 68, 530][second as usize % 8]
                }
                _ => 35 + queue_ms,
            };
            if outage {
                qos.probe_stalled(1);
            } else {
                qos.probe_reply(1, now, Duration::from_millis(rtt_ms));
            }
            if slow_observer {
                qos.probe_reply(2, now, Duration::from_millis(35));
            } else if scenario == Scenario::SlowObserverLeaves && second == 20 {
                qos.on_connection_close(2);
            }
        }
        if outage || collapse {
            qos.begin_video_send(1, DISPLAY, now - Duration::from_millis(160));
        } else {
            qos.viewers.get_mut(&1).unwrap().send_in_flight = None;
        }
        let observed_write_ms = match scenario {
            Scenario::RouteLatencyWithBacklog if changed_path => Some(150),
            Scenario::RouteLatencyStep
            | Scenario::RouteLatencyWithBacklog
            | Scenario::RisingPathQueue
            | Scenario::BurstAndProbeReordering => Some(4),
            _ => capacity.map(|_| queue_ms),
        };
        if let Some(observed_write_ms) = observed_write_ms {
            qos.viewers
                .get_mut(&1)
                .unwrap()
                .send_queue
                .insert(DISPLAY, (now, Duration::from_millis(observed_write_ms)));
        }
        if slow_observer && limited {
            qos.begin_video_send(2, DISPLAY, now - Duration::from_millis(160));
        }
        if scenario == Scenario::DecoderCap && limited {
            qos.viewers.get_mut(&1).unwrap().decoder_cap = Some((now, 8));
        }
        // The capture loop updates before encoding and runs at the controller's
        // cadence. This matters when fewer than two captures fit in a QoS window.
        if now >= next_capture {
            let previous = target;
            target = controller.update(now, qos.feedback(now, DISPLAY, [1, 2]));
            changes.0 += u32::from(previous.fps != target.fps);
            changes.1 += u32::from(previous.quality != target.quality);
            lowest.fps = lowest.fps.min(target.fps);
            lowest.quality = lowest.quality.min(target.quality);
            let changed = scenario != Scenario::StillAfterScroll || second < 12 || second >= 40;
            let encode_ms = if scenario == Scenario::EncoderThermalLimit && limited {
                88
            } else {
                3
            };
            if changed {
                controller.observe_encode(Duration::from_millis(encode_ms), true);
            }
            next_capture = now + target.frame_period();
        }
        if scenario.recovery_at().is_some_and(|at| second >= at) && target.fps >= 24 {
            first_24.get_or_insert(tick * TICK.as_millis() as u32);
        }
        if tick.is_multiple_of(SECOND) && [7, 10, 13, 19, 20, 25, 30, 40, 60].contains(&second) {
            snapshots.push(format!("{second}s={}/{:.3}", target.fps, target.quality));
        }
    }
    let recovery_ms = scenario
        .recovery_at()
        .zip(first_24)
        .map(|(at, reached)| reached - at * 1000);
    let queue_p95 = link_model.p95_ms();
    println!(
        "{scenario:?} min_fps={} min_quality={:.3} changes={}/{} recovery24_ms={recovery_ms:?} queue_p95_ms={queue_p95:?} overflow_mbit={:.2} {}",
        lowest.fps,
        lowest.quality,
        changes.0,
        changes.1,
        link_model.overflow_mbit,
        snapshots.join(" ")
    );
}

#[test]
#[ignore = "opt-in synthetic replay of the production adaptive controller"]
fn core_media_replay() {
    for scenario in [
        Scenario::LanMotion,
        Scenario::LongRttWithSpike,
        Scenario::RepeatedJitter,
        Scenario::BriefOutage,
        Scenario::BandwidthCollapse,
        Scenario::StillAfterScroll,
        Scenario::DecoderCap,
        Scenario::EncoderThermalLimit,
        Scenario::SlowObserverLeaves,
        Scenario::ClosedLoopCollapse,
        Scenario::ClosedLoopCompeting,
        Scenario::RouteLatencyStep,
        Scenario::RouteLatencyWithBacklog,
        Scenario::RisingPathQueue,
        Scenario::StableRttWithoutWriteFeedback,
        Scenario::BurstAndProbeReordering,
    ] {
        replay(scenario);
    }
}
