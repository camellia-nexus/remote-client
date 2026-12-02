//! Connection availability published by the control channel and device lease.

use camellia_remote_protocol::config::{self, Config};
use serde::{Deserialize, Serialize};
use std::{
    collections::HashMap,
    sync::{LazyLock, Mutex},
    time::{Duration, Instant},
};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum State {
    Stopped,
    #[default]
    Connecting,
    Ready,
    Retrying,
    Unavailable,
    ActionRequired,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Reason {
    #[default]
    None,
    IdentityUnreachable,
    Timeout,
    ConnectionRefused,
    InvalidKey,
    KeyMismatch,
    ApiUnavailable,
    NeedsDeployment,
    AuthorizationRevoked,
    InvalidAuthorization,
    ConfigurationError,
    IpcUnavailable,
    OutboundOnly,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Status {
    pub state: State,
    pub reason: Reason,
    pub retry_after_seconds: u64,
}

struct Endpoint {
    state: State,
    reason: Reason,
    since: Instant,
    retry_at: Option<Instant>,
}

struct Availability {
    generation: u64,
    endpoints: HashMap<String, Endpoint>,
    management: Reason,
}

static AVAILABILITY: LazyLock<Mutex<Availability>> = LazyLock::new(|| {
    Mutex::new(Availability {
        generation: 0,
        endpoints: HashMap::new(),
        management: Reason::None,
    })
});

pub fn begin(servers: &[String]) -> u64 {
    let mut availability = AVAILABILITY.lock().unwrap();
    availability.generation = availability.generation.wrapping_add(1);
    availability.endpoints = servers
        .iter()
        .map(|host| {
            (
                host.clone(),
                Endpoint {
                    state: State::Connecting,
                    reason: Reason::None,
                    since: Instant::now(),
                    retry_at: None,
                },
            )
        })
        .collect();
    availability.generation
}

pub fn generation() -> u64 {
    AVAILABILITY.lock().unwrap().generation
}

pub fn update(generation: u64, host: &str, state: State, reason: Reason, retry: Duration) {
    let mut availability = AVAILABILITY.lock().unwrap();
    if availability.generation != generation {
        return;
    }
    let Some(endpoint) = availability.endpoints.get_mut(host) else {
        return;
    };
    if endpoint.state == State::Ready || state == State::Ready {
        endpoint.since = Instant::now();
    }
    if endpoint.reason != reason || endpoint.state == State::Ready || state == State::Ready {
        if state == State::ActionRequired || state == State::Retrying {
            camellia_remote_protocol::log::warn!(
                "event=network_state_changed state={state:?} reason={reason:?}"
            );
        } else {
            camellia_remote_protocol::log::info!(
                "event=network_state_changed state={state:?} reason={reason:?}"
            );
        }
    }
    endpoint.state = state;
    endpoint.reason = reason;
    endpoint.retry_at = if retry.is_zero() {
        None
    } else {
        Instant::now().checked_add(retry)
    };
}

pub fn endpoint_is_ready(generation: u64, host: &str) -> bool {
    let availability = AVAILABILITY.lock().unwrap();
    availability.generation == generation
        && availability
            .endpoints
            .get(host)
            .is_some_and(|endpoint| endpoint.state == State::Ready)
}

pub fn has_ready_endpoint() -> bool {
    AVAILABILITY
        .lock()
        .unwrap()
        .endpoints
        .values()
        .any(|endpoint| endpoint.state == State::Ready)
}

pub fn management(reason: Reason) {
    let mut availability = AVAILABILITY.lock().unwrap();
    if availability.management != reason {
        if reason == Reason::None {
            camellia_remote_protocol::log::info!(
                "event=management_availability_changed reason={reason:?}"
            );
        } else {
            camellia_remote_protocol::log::warn!(
                "event=management_availability_changed reason={reason:?}"
            );
        }
        availability.management = reason;
    }
}

impl Availability {
    fn status(&self, now: Instant, incoming_allowed: bool) -> Status {
        let management_blocks = self.management != Reason::None && !incoming_allowed;
        if management_blocks {
            return Status {
                state: match self.management {
                    Reason::ApiUnavailable => State::Unavailable,
                    _ => State::ActionRequired,
                },
                reason: self.management,
                retry_after_seconds: 0,
            };
        }
        if self
            .endpoints
            .values()
            .any(|endpoint| endpoint.state == State::Ready)
        {
            return Status {
                state: State::Ready,
                reason: self.management,
                retry_after_seconds: 0,
            };
        }
        let Some(endpoint) = self.endpoints.values().min_by_key(|endpoint| {
            (
                match endpoint.state {
                    State::Connecting => 0,
                    State::Retrying => 1,
                    _ => 2,
                },
                endpoint.retry_at,
            )
        }) else {
            return if self.generation == 0 {
                Status::default()
            } else {
                Status {
                    state: State::ActionRequired,
                    reason: Reason::ConfigurationError,
                    retry_after_seconds: 0,
                }
            };
        };
        let mut state = endpoint.state;
        if state == State::Retrying
            && now.saturating_duration_since(endpoint.since) >= Duration::from_secs(30)
        {
            state = State::Unavailable;
        }
        Status {
            state,
            reason: endpoint.reason,
            retry_after_seconds: endpoint
                .retry_at
                .map(|deadline| {
                    deadline
                        .saturating_duration_since(now)
                        .as_secs()
                        .saturating_add(1)
                })
                .unwrap_or(0),
        }
    }
}

pub fn snapshot() -> Status {
    #[cfg(target_os = "ios")]
    return Status {
        state: State::Stopped,
        reason: Reason::OutboundOnly,
        retry_after_seconds: 0,
    };
    #[cfg(not(target_os = "ios"))]
    {
        if config::is_outgoing_only() {
            return Status {
                state: State::Stopped,
                reason: Reason::OutboundOnly,
                retry_after_seconds: 0,
            };
        }
        if config::option2bool("stop-service", &Config::get_option("stop-service")) {
            return Status {
                state: State::Stopped,
                ..Status::default()
            };
        }
        AVAILABILITY.lock().unwrap().status(
            Instant::now(),
            crate::hbbs_http::sync::incoming_connections_allowed(),
        )
    }
}

#[derive(Debug)]
pub enum ControlError {
    InvalidKey,
    KeyMismatch,
}

impl std::fmt::Display for ControlError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(match self {
            Self::InvalidKey => "Handshake failed: invalid rendezvous public key",
            Self::KeyMismatch => "Signature mismatch in key exchange",
        })
    }
}
impl std::error::Error for ControlError {}

pub fn connection_error(error: &camellia_remote_protocol::anyhow::Error) -> Reason {
    if let Some(error) = error.downcast_ref::<ControlError>() {
        return match error {
            ControlError::InvalidKey => Reason::InvalidKey,
            ControlError::KeyMismatch => Reason::KeyMismatch,
        };
    }
    if let Some(error) = error.downcast_ref::<std::io::Error>() {
        return match error.kind() {
            std::io::ErrorKind::TimedOut => Reason::Timeout,
            std::io::ErrorKind::ConnectionRefused => Reason::ConnectionRefused,
            std::io::ErrorKind::InvalidInput => Reason::ConfigurationError,
            _ => Reason::IdentityUnreachable,
        };
    }
    Reason::IdentityUnreachable
}

#[cfg(test)]
mod tests {
    use super::*;

    fn availability(now: Instant, state: State) -> Availability {
        Availability {
            generation: 1,
            endpoints: HashMap::from([(
                "working.example:52116".into(),
                Endpoint {
                    state,
                    reason: Reason::None,
                    since: now,
                    retry_at: None,
                },
            )]),
            management: Reason::None,
        }
    }

    #[test]
    fn a_failed_route_does_not_hide_a_registered_route() {
        let now = Instant::now();
        let mut availability = availability(now, State::Ready);
        availability.endpoints.insert(
            "[2001:db8::1]:52116".into(),
            Endpoint {
                state: State::Retrying,
                reason: Reason::Timeout,
                since: now,
                retry_at: now.checked_add(Duration::from_secs(3)),
            },
        );
        assert_eq!(availability.status(now, true).state, State::Ready);
        availability.management = Reason::ApiUnavailable;
        assert_eq!(availability.status(now, true).state, State::Ready);
        assert_eq!(availability.status(now, false).state, State::Unavailable);
        availability.management = Reason::AuthorizationRevoked;
        assert_eq!(availability.status(now, false).state, State::ActionRequired);
    }

    #[test]
    fn persistent_failure_is_not_indefinitely_connecting() {
        let now = Instant::now();
        let mut availability = availability(now, State::Retrying);
        let endpoint = availability.endpoints.values_mut().next().unwrap();
        endpoint.reason = Reason::ConnectionRefused;
        endpoint.retry_at = now.checked_add(Duration::from_secs(3));
        assert_eq!(availability.status(now, true).state, State::Retrying);
        assert_eq!(
            availability
                .status(now + Duration::from_secs(31), true)
                .state,
            State::Unavailable
        );
        assert_eq!(
            availability
                .status(now + Duration::from_secs(31), true)
                .reason,
            Reason::ConnectionRefused
        );
    }

    #[test]
    fn key_errors_remain_actionable_and_ipc_values_are_structured() {
        let now = Instant::now();
        let mut availability = availability(now, State::ActionRequired);
        availability.endpoints.values_mut().next().unwrap().reason = Reason::KeyMismatch;
        let status = availability.status(now, true);
        let json = serde_json::to_value(&status).unwrap();
        assert_eq!(json["state"], "action_required");
        assert_eq!(json["reason"], "key_mismatch");
        assert_eq!(serde_json::from_value::<Status>(json).unwrap(), status);
    }
}
