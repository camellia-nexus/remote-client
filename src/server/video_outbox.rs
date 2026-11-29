use camellia_remote_protocol::{
    message_proto::{message, misc, video_frame, Message, VideoFrame},
    protobuf::Message as _,
    tokio::{sync::Notify, time::Instant},
};
use std::{
    collections::{HashSet, VecDeque},
    sync::{Arc, Mutex},
    time::Duration,
};

const MAX_VIDEO_FRAMES: usize = 8;
const MAX_VIDEO_BYTES: usize = 24 * 1024 * 1024;
const MAX_FRAME_AGE: Duration = Duration::from_millis(180);

#[derive(Default)]
pub(super) struct VideoOutbox {
    state: Mutex<State>,
    ready: Notify,
}

#[derive(Default)]
struct State {
    packets: VecDeque<Packet>,
    needs_keyframe: HashSet<i32>,
    video_frames: usize,
    video_bytes: usize,
    writing_since: Option<Instant>,
}

struct Packet {
    created: Instant,
    display: i32,
    bytes: usize,
    message: Arc<Message>,
}

impl State {
    fn discard_display(&mut self, display: i32) {
        self.packets.retain(|packet| {
            if packet.display != display || packet.bytes == 0 {
                return true;
            }
            self.video_frames -= 1;
            self.video_bytes -= packet.bytes;
            false
        });
        self.needs_keyframe.insert(display);
    }

    fn has_room(&self, bytes: usize) -> bool {
        self.video_frames < MAX_VIDEO_FRAMES && self.video_bytes + bytes <= MAX_VIDEO_BYTES
    }

    fn expire_frames(&mut self, now: Instant) {
        while let Some(packet) = self
            .packets
            .iter()
            .find(|packet| packet.bytes != 0 && now.duration_since(packet.created) >= MAX_FRAME_AGE)
        {
            self.discard_display(packet.display);
        }
    }
}

pub(super) fn starts_with_keyframe(frame: &VideoFrame) -> bool {
    match &frame.union {
        Some(
            video_frame::Union::Vp8s(frames)
            | video_frame::Union::Vp9s(frames)
            | video_frame::Union::Av1s(frames)
            | video_frame::Union::H264s(frames)
            | video_frame::Union::H265s(frames),
        ) => frames.frames.first().is_some_and(|frame| frame.key),
        Some(video_frame::Union::Rgb(_) | video_frame::Union::Yuv(_)) => true,
        _ => false,
    }
}

impl VideoOutbox {
    pub(super) fn send(&self, message: Arc<Message>) {
        let mut state = self.state.lock().unwrap();
        let now = Instant::now();
        state.expire_frames(now);
        let (display, bytes) = match &message.union {
            Some(message::Union::VideoFrame(frame)) => {
                let display = frame.display;
                let bytes = message.compute_size() as usize;
                let key = starts_with_keyframe(frame);
                if !state.has_room(bytes) {
                    state.discard_display(display);
                }
                if bytes > MAX_VIDEO_BYTES || (!key && state.needs_keyframe.contains(&display)) {
                    return;
                }
                while !state.has_room(bytes) {
                    let Some(oldest) = state.packets.iter().find(|packet| packet.bytes != 0) else {
                        return;
                    };
                    let display = oldest.display;
                    state.discard_display(display);
                }
                state.needs_keyframe.remove(&display);
                state.video_frames += 1;
                state.video_bytes += bytes;
                (display, bytes)
            }
            Some(message::Union::Misc(misc)) => {
                let Some(misc::Union::SwitchDisplay(switch)) = &misc.union else {
                    return;
                };
                let display = switch.display;
                state.discard_display(display);
                state.packets.retain(|p| p.display != display);
                (display, 0)
            }
            _ => return,
        };
        state.packets.push_back(Packet {
            created: now,
            display,
            bytes,
            message,
        });
        drop(state);
        self.ready.notify_one();
    }

    pub(super) fn needs_keyframe(&self, display: usize) -> bool {
        let mut state = self.state.lock().unwrap();
        let now = Instant::now();
        state.expire_frames(now);
        state.needs_keyframe.contains(&(display as i32))
            && state
                .writing_since
                .is_none_or(|start| now.duration_since(start) < MAX_FRAME_AGE)
    }

    pub(super) fn invalidate(&self, display: usize) {
        self.state.lock().unwrap().discard_display(display as i32);
    }

    pub(super) fn sent(&self) {
        self.state.lock().unwrap().writing_since = None;
    }

    pub(super) async fn next(&self) -> (Instant, Arc<Message>) {
        loop {
            let ready = self.ready.notified();
            {
                let mut state = self.state.lock().unwrap();
                let now = Instant::now();
                state.expire_frames(now);
                if let Some(packet) = state.packets.pop_front() {
                    if packet.bytes != 0 {
                        state.video_frames -= 1;
                        state.video_bytes -= packet.bytes;
                        state.writing_since = Some(now);
                    }
                    return (packet.created, packet.message);
                }
            }
            ready.await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use camellia_remote_protocol::{message_proto::EncodedVideoFrames, tokio};

    fn frame(key: bool) -> Arc<Message> {
        let mut frame = VideoFrame::new();
        frame.set_vp9s(EncodedVideoFrames {
            frames: vec![camellia_remote_protocol::message_proto::EncodedVideoFrame {
                key,
                ..Default::default()
            }],
            ..Default::default()
        });
        let mut message = Message::new();
        message.set_video_frame(frame);
        Arc::new(message)
    }

    #[tokio::test]
    async fn overflow_waits_for_independent_frame_without_blocking_other_viewers() {
        let slow = VideoOutbox::default();
        let fast = VideoOutbox::default();
        for index in 0..=MAX_VIDEO_FRAMES {
            let packet = frame(index == 0);
            slow.send(packet.clone());
            fast.send(packet.clone());
            let (_, received) = fast.next().await;
            assert!(Arc::ptr_eq(&packet, &received));
            fast.sent();
        }
        assert!(slow.needs_keyframe(0));
        assert!(slow.state.lock().unwrap().packets.is_empty());
        slow.send(frame(false));
        assert!(slow.state.lock().unwrap().packets.is_empty());
        let keyframe = frame(true);
        slow.send(keyframe.clone());
        let (_, received) = slow.next().await;
        assert!(Arc::ptr_eq(&keyframe, &received));
        assert!(!slow.needs_keyframe(0));
    }
}
