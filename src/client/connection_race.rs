use camellia_remote_protocol::{
    anyhow::Context,
    futures::{
        future::{select_ok, BoxFuture},
        stream::FuturesUnordered,
        StreamExt,
    },
    log, tokio, ResultType,
};
use std::time::Duration;
use tokio::time::{self, Instant};

const LAN_STAGGER: Duration = Duration::from_millis(150);

pub(super) async fn race_lan<'a, T>(attempts: Vec<BoxFuture<'a, ResultType<T>>>) -> ResultType<T> {
    let mut attempts = attempts.into_iter().peekable();
    let first = attempts.next().context("No LAN connection candidates")?;
    let mut active = FuturesUnordered::from_iter([first]);
    let mut deadline = Instant::now() + LAN_STAGGER;
    loop {
        tokio::select! {
            biased;
            Some(result) = active.next() => match result {
                Ok(verified) => return Ok(verified),
                Err(error) if active.is_empty() => {
                    let Some(next) = attempts.next() else {
                        return Err(error);
                    };
                    active.push(next);
                    deadline = Instant::now() + LAN_STAGGER;
                }
                Err(_) => {}
            },
            _ = time::sleep_until(deadline), if attempts.peek().is_some() => {
                if let Some(next) = attempts.next() {
                    active.push(next);
                    deadline = Instant::now() + LAN_STAGGER;
                }
            }
        }
    }
}

pub(super) fn relay_delay(punch_ms: u64) -> Duration {
    Duration::from_millis(punch_ms.saturating_mul(2).clamp(600, 1_500))
}

pub(super) async fn race_wan<T>(
    mut direct: BoxFuture<'_, ResultType<T>>,
    relay: BoxFuture<'_, ResultType<T>>,
    delay: Duration,
) -> ResultType<T> {
    tokio::select! {
        biased;
        result = &mut direct => match result {
            Ok(winner) => Ok(winner),
            Err(error) => {
                log::debug!("Direct candidate group ended before relay delay: {error}");
                relay.await
            }
        },
        _ = time::sleep(delay) => Ok(select_ok([direct, relay]).await?.0),
    }
}

#[cfg(test)]
#[path = "../../performance/connection_race_replay.rs"]
mod replay;
