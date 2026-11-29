use super::*;
use camellia_remote_protocol::{
    bail,
    futures::future::{join_all, FutureExt},
};
use std::sync::atomic::{AtomicUsize, Ordering};

#[derive(Clone, Copy)]
struct Attempt {
    path: &'static str,
    ms: u64,
    verified: bool,
}

const fn attempt(path: &'static str, ms: u64, verified: bool) -> Attempt {
    Attempt { path, ms, verified }
}

async fn dial(attempt: Attempt, starts: &AtomicUsize) -> ResultType<&'static str> {
    starts.fetch_add(1, Ordering::Relaxed);
    time::sleep(Duration::from_millis(attempt.ms)).await;
    if !attempt.verified {
        bail!("replayed candidate failed");
    }
    Ok(attempt.path)
}

type Measurement = (&'static str, u128, usize);

async fn lan(attempts: &[Attempt], fixed_stagger: bool) -> Measurement {
    let starts = AtomicUsize::new(0);
    let started = Instant::now();
    let result = if fixed_stagger {
        select_ok(
            attempts
                .iter()
                .copied()
                .enumerate()
                .map(|(slot, candidate)| {
                    let starts = &starts;
                    async move {
                        if slot > 0 {
                            time::sleep(LAN_STAGGER * slot as u32).await;
                        }
                        dial(candidate, starts).await
                    }
                    .boxed()
                }),
        )
        .await
        .map(|(winner, _)| winner)
    } else {
        race_lan(
            attempts
                .iter()
                .copied()
                .map(|candidate| dial(candidate, &starts).boxed())
                .collect(),
        )
        .await
    };
    (
        result.unwrap_or("failed"),
        started.elapsed().as_millis(),
        starts.into_inner(),
    )
}

async fn wan(direct: Attempt, relay: Attempt, delay: Duration, budget: Duration) -> Measurement {
    let direct_starts = AtomicUsize::new(0);
    let relay_starts = AtomicUsize::new(0);
    let started = Instant::now();
    let result = time::timeout(
        budget,
        race_wan(
            dial(direct, &direct_starts).boxed(),
            dial(relay, &relay_starts).boxed(),
            delay,
        ),
    )
    .await;
    (
        match result {
            Ok(Ok(path)) => path,
            Ok(Err(_)) => "failed",
            Err(_) => "deadline",
        },
        started.elapsed().as_millis(),
        relay_starts.into_inner(),
    )
}

#[tokio::test]
#[ignore = "opt-in controlled timings for the production connection scheduler"]
async fn core_route_replay() {
    const LAN_CASES: [(&str, &[Attempt], &str); 6] = [
        (
            "healthy-v6",
            &[attempt("v6", 18, true), attempt("v4", 18, true)],
            "v6",
        ),
        (
            "v6-refused",
            &[attempt("v6", 8, false), attempt("v4", 18, true)],
            "v4",
        ),
        (
            "v6-blackhole",
            &[attempt("v6", 850, false), attempt("v4", 18, true)],
            "v4",
        ),
        (
            "stale-identity",
            &[attempt("v6", 35, false), attempt("v4", 18, true)],
            "v4",
        ),
        (
            "multiple-failed",
            &[
                attempt("v6", 8, false),
                attempt("v4", 8, false),
                attempt("v6-alt", 18, true),
            ],
            "v6-alt",
        ),
        (
            "all-failed",
            &[attempt("v6", 8, false), attempt("v4", 18, false)],
            "failed",
        ),
    ];
    for (name, baseline, candidate) in
        join_all(LAN_CASES.map(|(name, attempts, expected)| async move {
            let (baseline, candidate) = tokio::join!(lan(attempts, true), lan(attempts, false));
            assert_eq!(baseline.0, expected);
            assert_eq!(candidate.0, expected);
            assert_eq!(candidate.2, baseline.2);
            (name, baseline, candidate)
        }))
        .await
    {
        println!("LAN {name} fixed={baseline:?} advance-on-failure={candidate:?}");
    }

    const WAN_CASES: [(&str, Attempt, Attempt, u64, &str); 7] = [
        (
            "fast-direct",
            attempt("direct", 65, true),
            attempt("relay", 90, true),
            30,
            "direct",
        ),
        (
            "long-path",
            attempt("direct", 870, true),
            attempt("relay", 450, true),
            550,
            "direct",
        ),
        (
            "udp-blocked-tcp-ok",
            attempt("direct", 430, true),
            attempt("relay", 180, true),
            150,
            "direct",
        ),
        (
            "direct-blackhole",
            attempt("direct", 1_520, false),
            attempt("relay", 220, true),
            150,
            "relay",
        ),
        (
            "direct-verification-rejected",
            attempt("direct", 100, false),
            attempt("relay", 220, true),
            150,
            "relay",
        ),
        (
            "relay-rejected",
            attempt("direct", 970, true),
            attempt("relay", 180, false),
            150,
            "direct",
        ),
        (
            "both-stalled",
            attempt("direct", 3_000, false),
            attempt("relay", 3_000, false),
            600,
            "deadline",
        ),
    ];
    let budget = Duration::from_secs(2);
    for (name, current, eager, serial) in join_all(WAN_CASES.map(
        |(name, direct, relay, punch, expected)| async move {
            let current_delay = relay_delay(punch);
            let (current, eager, serial) = tokio::join!(
                wan(direct, relay, current_delay, budget),
                wan(direct, relay, Duration::ZERO, budget),
                wan(direct, relay, budget + Duration::from_secs(1), budget),
            );
            assert_eq!(current.0, expected);
            (name, current, eager, serial)
        },
    ))
    .await
    {
        println!("WAN {name} current={current:?} eager={eager:?} sequential={serial:?}");
    }
}
