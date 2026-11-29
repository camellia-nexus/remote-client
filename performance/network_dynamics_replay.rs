use super::*;

pub(super) const PASSWORD: &str = "virtual-desktop-fixture";
const PROBE_INTERVAL: Duration = Duration::from_millis(100);

struct Phase {
    name: String,
    started: Instant,
    duration: Duration,
    frames: u32,
    received: u32,
    keyframes: u32,
    bytes: usize,
    probe_count: u32,
    echo_ms: Vec<u128>,
    target_kbps: Vec<u32>,
    first_frame_ms: Option<u128>,
    gap_max_ms: u128,
    decode_errors: u32,
}

impl Phase {
    fn new(name: String, started: Instant) -> Self {
        Self {
            name,
            started,
            duration: Duration::ZERO,
            frames: 0,
            received: 0,
            keyframes: 0,
            bytes: 0,
            probe_count: 0,
            echo_ms: Vec::new(),
            target_kbps: Vec::new(),
            first_frame_ms: None,
            gap_max_ms: 0,
            decode_errors: 0,
        }
    }

    fn report(&mut self) {
        self.echo_ms.sort_unstable();
        let p95 = (self.echo_ms.len() * 95)
            .div_ceil(100)
            .checked_sub(1)
            .map(|i| self.echo_ms[i]);
        println!(
            "LIVE phase={} duration_ms={} decoded={} received={} keyframes={} bytes={} first_ms={:?} max_gap_ms={} echoes={}/{} echo_p95_ms={p95:?} echo_max_ms={:?} target_kbps={:?} decode_errors={}",
            self.name, self.duration.as_millis(), self.frames, self.received, self.keyframes, self.bytes, self.first_frame_ms,
            self.gap_max_ms, self.echo_ms.len(), self.probe_count, self.echo_ms.last(),
            self.target_kbps, self.decode_errors,
        );
    }
}

fn decode(decoder: &mut Option<VideoHandler>, frame: VideoFrame) -> ResultType<bool> {
    let handler = decoder.get_or_insert_with(|| {
        VideoHandler::new(CodecFormat::from(&frame), frame.display as usize)
    });
    handler.handle_frame(frame, &mut true, &mut None)
}

pub(super) async fn run(
    peer: &mut Stream,
    interface: &LabInterface,
    hash: Hash,
    sync_dir: &Path,
    ready: &str,
) -> ResultType<()> {
    let decoder_cap = std::env::var("CAMELLIA_LAB_DECODER_CAP")
        .ok()
        .filter(|value| !value.is_empty())
        .map(|value| value.parse::<u32>())
        .transpose()?;
    let mut pause = std::env::var("CAMELLIA_LAB_PAUSE_MS")
        .ok()
        .filter(|value| !value.is_empty())
        .map(|value| value.parse::<u64>().map(Duration::from_millis))
        .transpose()?;
    handle_hash(interface.get_lch(), PASSWORD, hash, interface, peer).await;
    let mut decoder = None;
    let started = Instant::now();
    tokio::time::timeout(Duration::from_secs(12), async {
        let mut authorized = false;
        loop {
            let data = peer.next().await.context("desktop closed during login")??;
            match Message::parse_from_bytes(&data)?.union {
                Some(message::Union::LoginResponse(reply)) => match reply.union {
                    Some(login_response::Union::PeerInfo(info)) => {
                        assert!(!info.displays.is_empty());
                        authorized = true;
                    }
                    other => bail!("virtual desktop login failed: {other:?}"),
                },
                Some(message::Union::VideoFrame(frame)) if authorized => {
                    if crate::common::video_starts_with_keyframe(&frame)
                        && decode(&mut decoder, frame)?
                    {
                        return Ok::<_, camellia_remote_protocol::anyhow::Error>(());
                    }
                }
                Some(message::Union::TestDelay(delay)) if !delay.from_client => {
                    let mut answer = Message::new();
                    answer.set_test_delay(delay);
                    peer.send(&answer).await?;
                }
                _ => {}
            }
        }
    })
    .await
    .context("virtual desktop missed first decoded frame")??;
    println!(
        "LIVE desktop_first_frame_ms={}",
        started.elapsed().as_millis()
    );
    fs::write(sync_dir.join(ready), b"")?;

    let mut phases = vec![Phase::new("startup".to_owned(), Instant::now())];
    let mut phase_index = 0;
    let mut sequence = 1000;
    let mut pending = HashMap::new();
    let mut last_frame = Instant::now();
    let mut waiting_for_keyframe = false;
    let mut timer = tokio::time::interval(PROBE_INTERVAL);
    timer.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    let phase_file = sync_dir.join("phase");
    let stop_file = sync_dir.join(format!("{ready}.stop"));
    let mut last_decoder_report = Instant::now();
    let mut reported_decoder_cap = false;
    tokio::time::timeout(Duration::from_secs(55), async {
        loop {
            tokio::select! {
                _ = timer.tick() => {
                    if stop_file.exists() {
                        phases[phase_index].duration = Instant::now() - phases[phase_index].started;
                        break;
                    }
                    if let Ok(stage) = fs::read_to_string(&phase_file) {
                        let stage = stage.trim();
                        let now = Instant::now();
                        if stage == "end" {
                            phases[phase_index].duration = now - phases[phase_index].started;
                            break;
                        }
                        if stage != phases[phase_index].name {
                            phases[phase_index].duration = now - phases[phase_index].started;
                            phases.push(Phase::new(stage.to_owned(), now));
                            phase_index += 1;
                        }
                        if stage == "all-connected" {
                            if let Some(pause) = pause.take() {
                                tokio::time::sleep(pause).await;
                            }
                        }
                        if let Some(cap) = decoder_cap {
                            let active = stage == "decoder-cap";
                            if active != reported_decoder_cap
                                || (active && now - last_decoder_report >= Duration::from_secs(1))
                            {
                                let mut misc = Misc::new();
                                misc.set_auto_adjust_fps(if active { cap } else { 0 });
                                let mut message = Message::new();
                                message.set_misc(misc);
                                peer.send(&message).await?;
                                reported_decoder_cap = active;
                                last_decoder_report = now;
                            }
                        }
                    }
                    let mut message = Message::new();
                    message.set_test_delay(TestDelay { time: sequence, from_client: true, ..Default::default() });
                    pending.insert(sequence, (Instant::now(), phase_index));
                    phases[phase_index].probe_count += 1;
                    peer.send(&message).await?;
                    sequence += 1;
                }
                received = peer.next() => {
                    let bytes = received.context("desktop transport closed during the trace")??;
                    let message = Message::parse_from_bytes(&bytes)?;
                    let phase = &mut phases[phase_index];
                    match message.union {
                        Some(message::Union::VideoFrame(frame)) => {
                            phase.received += 1;
                            phase.bytes += bytes.len();
                            let key = crate::common::video_starts_with_keyframe(&frame);
                            phase.keyframes += u32::from(key);
                            if waiting_for_keyframe && !key {
                                continue;
                            }
                            match decode(&mut decoder, frame) {
                                Ok(true) => {
                                    let now = Instant::now();
                                    phase.frames += 1;
                                    phase.first_frame_ms.get_or_insert((now - phase.started).as_millis());
                                    phase.gap_max_ms = phase.gap_max_ms.max((now - last_frame).as_millis());
                                    last_frame = now;
                                    waiting_for_keyframe = false;
                                }
                                Ok(false) => {}
                                Err(_) => {
                                    phase.decode_errors += 1;
                                    waiting_for_keyframe = true;
                                    decoder = None;
                                }
                            }
                        }
                        Some(message::Union::TestDelay(delay)) if delay.from_client => {
                            if let Some((sent, phase)) = pending.remove(&delay.time) {
                                phases[phase].echo_ms.push(sent.elapsed().as_millis());
                            }
                        }
                        Some(message::Union::TestDelay(delay)) => {
                            phase.target_kbps.push(delay.target_bitrate);
                            let mut answer = Message::new();
                            answer.set_test_delay(delay);
                            peer.send(&answer).await?;
                        }
                        _ => {}
                    }
                }
            }
        }
        Ok::<_, camellia_remote_protocol::anyhow::Error>(())
    })
    .await??;
    for phase in &mut phases {
        phase.report();
    }
    let final_phase = &phases[phase_index];
    assert!(final_phase.frames > 0 && !final_phase.echo_ms.is_empty());
    Ok(())
}
