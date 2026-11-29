use super::*;
use std::{fs, path::Path};

#[path = "network_dynamics_replay.rs"]
mod dynamics;
#[path = "network_file_replay.rs"]
mod file_replay;

const HOST_ID: &str = "61381001";
const VIEWER_ID: &str = "61381002";

#[derive(Clone)]
struct LabInterface(Arc<RwLock<LoginConfigHandler>>);

#[async_trait]
impl Interface for LabInterface {
    fn send(&self, _: Data) {}

    fn msgbox(&self, _: &str, _: &str, _: &str, _: &str) {}

    fn handle_login_error(&self, _: &ErrorEnvelope) -> bool {
        false
    }

    fn handle_peer_info(&self, _: PeerInfo) {}

    fn set_multiple_windows_session(&self, _: Vec<WindowsSession>) {}

    async fn handle_hash(&self, _: &str, _: Hash, _: &mut Stream) {}

    async fn handle_login_from_ui(&self, _: String, _: String, _: String, _: bool, _: &mut Stream) {
    }

    async fn handle_test_delay(&self, _: TestDelay, _: &mut Stream) {}

    fn get_lch(&self) -> Arc<RwLock<LoginConfigHandler>> {
        self.0.clone()
    }
}

async fn verified_session(
    run: &str,
    key: &str,
    interface: LabInterface,
) -> ResultType<(Stream, Option<KcpStream>, Hash)> {
    let started = Instant::now();
    let target = interface.get_id();
    let conn_type = interface.0.read().unwrap().conn_type;
    let ((mut peer, direct, _, endpoint, transport), _) =
        Client::start(&target, key, "", conn_type, interface).await?;
    let verified_ms = started.elapsed().as_millis();
    let hash = tokio::time::timeout(Duration::from_secs(5), async {
        loop {
            let data = peer
                .next()
                .await
                .context("peer closed before login challenge")??;
            if let Some(message::Union::Hash(hash)) = Message::parse_from_bytes(&data)?.union {
                return Ok::<_, camellia_remote_protocol::anyhow::Error>(hash);
            }
        }
    })
    .await??;
    println!(
        "SESSION {run} transport={transport} direct={direct} verified_ms={verified_ms} challenge_ms={}",
        started.elapsed().as_millis()
    );
    probe(&mut peer, 1, run).await?;
    Ok((peer, endpoint, hash))
}

async fn probe(peer: &mut Stream, sequence: i64, label: &str) -> ResultType<()> {
    let started = Instant::now();
    let mut message = Message::new();
    message.set_test_delay(TestDelay {
        time: sequence,
        from_client: true,
        ..Default::default()
    });
    peer.send(&message).await?;
    tokio::time::timeout(Duration::from_secs(8), async {
        loop {
            let data = peer
                .next()
                .await
                .context("peer closed during control echo")??;
            if let Some(message::Union::TestDelay(reply)) = Message::parse_from_bytes(&data)?.union
            {
                if reply.from_client && reply.time == sequence {
                    return Ok::<_, camellia_remote_protocol::anyhow::Error>(());
                }
                if !reply.from_client {
                    let mut answer = Message::new();
                    answer.set_test_delay(reply);
                    peer.send(&answer).await?;
                }
            }
        }
    })
    .await??;
    println!("ECHO {label} elapsed_ms={}", started.elapsed().as_millis());
    Ok(())
}

async fn await_marker(path: &Path) -> ResultType<()> {
    tokio::time::timeout(Duration::from_secs(8), async {
        while !path.exists() {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    })
    .await?;
    Ok(())
}

#[tokio::test]
#[ignore = "run with performance/connection_network_lab.sh"]
async fn core_connection_network_replay() -> ResultType<()> {
    let _ = camellia_remote_protocol::env_logger::builder()
        .is_test(true)
        .try_init();
    let role = std::env::var("CAMELLIA_LAB_ROLE")?;
    let scenario = std::env::var("CAMELLIA_LAB_SCENARIO")?;
    let rendezvous = std::env::var("CAMELLIA_LAB_RENDEZVOUS")?;
    let key = std::env::var("CAMELLIA_LAB_PUBLIC_KEY")?;
    let sync_dir = std::env::var("CAMELLIA_LAB_SYNC")?;
    let sync_dir = Path::new(&sync_dir);
    let host_id = std::env::var("CAMELLIA_LAB_HOST_ID").unwrap_or_else(|_| HOST_ID.to_owned());
    let viewer_id =
        std::env::var("CAMELLIA_LAB_VIEWER_ID").unwrap_or_else(|_| VIEWER_ID.to_owned());
    let ws = scenario.starts_with("wss") || scenario == "live-wss";
    let live = scenario.starts_with("live-");
    Config::set_option(
        keys::OPTION_CUSTOM_RENDEZVOUS_SERVER.to_owned(),
        rendezvous.clone(),
    );
    Config::set_option("key".to_owned(), key.clone());
    Config::set_option(
        keys::OPTION_ALLOW_WEBSOCKET.to_owned(),
        if ws { "Y" } else { "N" }.to_owned(),
    );
    if ws {
        Config::set_option(
            "api-server".to_owned(),
            "https://lab-remote.test".to_owned(),
        );
    }
    config::LocalConfig::set_option(keys::OPTION_ENABLE_IPV6_PUNCH.to_owned(), "N".to_owned());
    config::LocalConfig::set_option(
        keys::OPTION_ENABLE_UDP_PUNCH.to_owned(),
        if matches!(
            scenario.as_str(),
            "direct"
                | "reconnect"
                | "blackout"
                | "address-switch"
                | "live-smoke"
                | "live-tcp"
                | "live-relay"
                | "live-wss"
                | "live-switch"
                | "live-reverse"
        ) {
            "N"
        } else {
            "Y"
        }
        .to_owned(),
    );

    if role == "host" {
        Config::set_id(&host_id);
        if live {
            Config::set_option(keys::OPTION_APPROVE_MODE.to_owned(), "password".to_owned());
            Config::set_option(
                keys::OPTION_VERIFICATION_METHOD.to_owned(),
                "use-permanent-password".to_owned(),
            );
            assert!(Config::set_permanent_password(dynamics::PASSWORD));
            if std::env::var("CAMELLIA_LAB_MATRIX").as_deref() == Ok("mixed") {
                Config::set_option(keys::OPTION_ENABLE_FILE_TRANSFER.to_owned(), "Y".to_owned());
            }
        }
        config::BUILTIN_SETTINGS
            .write()
            .unwrap()
            .insert(keys::OPTION_REGISTER_DEVICE.to_owned(), "N".to_owned());
        Config::set_key_confirmed(false);
        if live {
            crate::common::set_server_running(true);
            crate::rendezvous_mediator::RendezvousMediator::start_all().await;
        } else {
            crate::rendezvous_mediator::RendezvousMediator::start(crate::server::new(), rendezvous)
                .await?;
        }
        return Ok(());
    }
    if role != "viewer" && role != "file" {
        bail!("unknown network lab role {role}");
    }
    Config::set_id(&viewer_id);
    let interface = LabInterface(Arc::new(RwLock::new(LoginConfigHandler {
        id: host_id.clone(),
        session_id: viewer_id.parse()?,
        failed_transport: match std::env::var("CAMELLIA_LAB_FAILED_TRANSPORT").as_deref() {
            Ok("TCP") => Some("TCP"),
            Ok("UDP") => Some("UDP"),
            _ => None,
        },
        conn_type: if role == "file" {
            ConnType::FILE_TRANSFER
        } else {
            ConnType::DEFAULT_CONN
        },
        force_relay: ws || matches!(scenario.as_str(), "reconnect" | "live-relay"),
        ..Default::default()
    })));
    if live {
        let mut login = interface.0.write().unwrap();
        login.set_option(keys::OPTION_DISABLE_AUDIO.to_owned(), "Y".to_owned());
        login.set_option(keys::OPTION_DISABLE_CLIPBOARD.to_owned(), "Y".to_owned());
    }

    if scenario == "wss-untrusted" {
        let Err(error) = Client::start(&host_id, &key, "", ConnType::DEFAULT_CONN, interface).await
        else {
            bail!("a server certificate from the untrusted lab CA was accepted");
        };
        let invalid_data = error
            .chain()
            .filter_map(|cause| cause.downcast_ref::<std::io::Error>())
            .any(|cause| cause.kind() == std::io::ErrorKind::InvalidData);
        assert!(
            invalid_data || error.to_string() == "WebSocket destination TLS handshake failed",
            "{error:#}"
        );
        println!("REJECTED tls=untrusted");
        return Ok(());
    }

    let (mut peer, _endpoint, hash) = verified_session("first", &key, interface.clone()).await?;
    if role == "file" {
        return file_replay::run(&mut peer, &interface, hash, sync_dir).await;
    }
    if live {
        let ready = std::env::var("CAMELLIA_LAB_READY").unwrap_or_else(|_| "connected".to_owned());
        dynamics::run(&mut peer, &interface, hash, sync_dir, &ready).await?;
        if scenario == "live-switch" {
            drop(peer);
            fs::write(sync_dir.join("first-part-complete"), b"")?;
            await_marker(&sync_dir.join("resume")).await?;
            let (mut replacement, _endpoint, hash) =
                verified_session("after-switch", &key, interface.clone()).await?;
            dynamics::run(&mut replacement, &interface, hash, sync_dir, &ready).await?;
        }
        return Ok(());
    }
    if scenario == "blackout" {
        fs::write(sync_dir.join("connected"), b"")?;
        await_marker(&sync_dir.join("cut")).await?;
        probe(&mut peer, 2, "during-blackout").await?;
        probe(&mut peer, 3, "after-blackout").await?;
    } else if scenario == "address-switch" {
        fs::write(sync_dir.join("connected"), b"")?;
        await_marker(&sync_dir.join("resume")).await?;
        let (replacement, _, _) = verified_session("after-address-switch", &key, interface).await?;
        assert_ne!(peer.local_addr().ip(), replacement.local_addr().ip());
    } else if scenario == "reconnect" {
        fs::write(sync_dir.join("connected"), b"")?;
        let disconnected = Instant::now();
        tokio::time::timeout(Duration::from_secs(8), async {
            while let Some(Ok(_)) = peer.next().await {}
        })
        .await?;
        println!(
            "DISCONNECT elapsed_ms={}",
            disconnected.elapsed().as_millis()
        );
        fs::write(sync_dir.join("disconnected"), b"")?;
        await_marker(&sync_dir.join("resume")).await?;
        verified_session("after-restart", &key, interface).await?;
    }
    Ok(())
}
