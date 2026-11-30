use super::{
    clamp_utf8, LanEndpoint, PeerDiscoveryResult, MAX_DISCOVERED_PEERS, MAX_DISCOVERY_PACKETS,
    MAX_ENDPOINTS_PER_PEER, MAX_HOSTNAME_LEN, MAX_PEER_ID_LEN, MAX_PLATFORM_LEN,
};
use camellia_remote_protocol::{
    config::{Config, DiscoveryPeer},
    crypto::sign,
    tokio::sync::mpsc::Sender,
    ResultType,
};
#[cfg(not(target_os = "ios"))]
use camellia_remote_protocol::{
    sha2::{Digest, Sha256},
    whoami,
};
use if_addrs::{IfAddr, Interface};
#[cfg(not(target_os = "ios"))]
use mdns_sd::ServiceInfo;
use mdns_sd::{ResolvedService, ScopedIp, ServiceDaemon, ServiceEvent};
use std::{
    collections::HashMap,
    net::{SocketAddr, SocketAddrV6},
    time::Instant,
};

const SERVICE_TYPE: &str = "_camellia-remote._tcp.local.";

struct Daemon(ServiceDaemon);

impl Daemon {
    fn new() -> ResultType<Self> {
        Ok(Self(ServiceDaemon::new()?))
    }
}

impl Drop for Daemon {
    fn drop(&mut self) {
        let _ = self.0.shutdown();
    }
}

#[cfg(not(target_os = "ios"))]
pub(crate) struct Publisher {
    daemon: Daemon,
    fullname: String,
    pub(crate) id: String,
}

#[cfg(not(target_os = "ios"))]
impl Publisher {
    pub(crate) fn new(id: String, port: u16) -> ResultType<Self> {
        let (_, key) = Config::get_key_pair();
        let fingerprint = Sha256::digest(&key);
        let instance = format!(
            "camellia-{:016x}",
            u64::from_be_bytes(fingerprint[..8].try_into()?)
        );
        let mut hostname = crate::whoami_hostname();
        clamp_utf8(&mut hostname, MAX_HOSTNAME_LEN);
        let properties = HashMap::from([
            ("id".into(), id.clone()),
            ("key".into(), crate::encode64(key)),
            ("name".into(), hostname),
            ("platform".into(), whoami::platform().to_string()),
        ]);
        let service = ServiceInfo::new(
            SERVICE_TYPE,
            &instance,
            &format!("{instance}.local."),
            "",
            port,
            properties,
        )?
        .enable_addr_auto();
        let fullname = service.get_fullname().to_owned();
        let daemon = Daemon::new()?;
        daemon.0.register(service)?;
        #[cfg(target_os = "android")]
        let _ = scrap::android::call_main_service_set_by_name("lan_multicast", Some("on"), None);
        Ok(Self {
            daemon,
            fullname,
            id,
        })
    }
}

#[cfg(not(target_os = "ios"))]
impl Drop for Publisher {
    fn drop(&mut self) {
        let _ = self.daemon.0.unregister(&self.fullname);
        #[cfg(target_os = "android")]
        let _ = scrap::android::call_main_service_set_by_name("lan_multicast", Some("off"), None);
    }
}

fn same_subnet(address: &ScopedIp, interface: &Interface) -> bool {
    if interface.is_loopback() {
        return false;
    }
    match (address, &interface.addr) {
        (ScopedIp::V4(remote), IfAddr::V4(local)) => {
            let mask = u32::from(local.netmask);
            mask != 0
                && remote
                    .interface_ids()
                    .iter()
                    .any(|id| Some(id.index) == interface.index)
                && (u32::from(*remote.addr()) & mask) == (u32::from(local.ip) & mask)
        }
        (ScopedIp::V6(remote), IfAddr::V6(local)) => {
            let mask = u128::from(local.netmask);
            mask != 0
                && Some(remote.scope_id().index) == interface.index
                && (u128::from(*remote.addr()) & mask) == (u128::from(local.ip) & mask)
        }
        _ => false,
    }
}

fn socket_address(address: &ScopedIp, port: u16, interfaces: &[Interface]) -> Option<SocketAddr> {
    let ip = address.to_ip_addr();
    if ip.is_unspecified()
        || ip.is_multicast()
        || ip.is_loopback()
        || !interfaces
            .iter()
            .any(|interface| same_subnet(address, interface))
    {
        return None;
    }
    match address {
        ScopedIp::V4(v4) => Some(SocketAddr::from((*v4.addr(), port))),
        ScopedIp::V6(v6) => {
            let ip = *v6.addr();
            let scope = if ip.is_unicast_link_local() {
                v6.scope_id().index
            } else {
                0
            };
            if ip.to_ipv4_mapped().is_some() || (ip.is_unicast_link_local() && scope == 0) {
                return None;
            }
            Some(SocketAddr::V6(SocketAddrV6::new(ip, port, 0, scope)))
        }
        _ => None,
    }
}

fn resolve(
    service: ResolvedService,
    local_id: &str,
    interfaces: &[Interface],
) -> Option<Vec<PeerDiscoveryResult>> {
    let id = service.get_property_val_str("id")?;
    let key = service.get_property_val_str("key")?;
    let port = service.get_port();
    if id == local_id
        || id.len() > MAX_PEER_ID_LEN
        || !crate::common::is_valid_untrusted_peer_id(id)
        || key.len() != 44
        || port == 0
    {
        return None;
    }
    let key = sign::PublicKey::from_slice(&crate::decode64(key).ok()?)?;
    let mut peer = DiscoveryPeer {
        id: id.to_owned(),
        hostname: service
            .get_property_val_str("name")
            .unwrap_or_default()
            .to_owned(),
        platform: service
            .get_property_val_str("platform")
            .unwrap_or_default()
            .to_owned(),
        online: true,
        ..Default::default()
    };
    clamp_utf8(&mut peer.hostname, MAX_HOSTNAME_LEN);
    clamp_utf8(&mut peer.platform, MAX_PLATFORM_LEN);
    let mut addresses: Vec<_> = service
        .get_addresses()
        .iter()
        .filter_map(|address| socket_address(address, port, interfaces))
        .collect();
    addresses.sort_unstable();
    addresses.dedup();
    let limit = MAX_ENDPOINTS_PER_PEER / 2;
    let addresses = addresses
        .iter()
        .filter(|addr| addr.is_ipv4())
        .take(limit)
        .chain(addresses.iter().filter(|addr| addr.is_ipv6()).take(limit));
    Some(
        addresses
            .map(|&addr| PeerDiscoveryResult {
                peer: peer.clone(),
                endpoint: Some(LanEndpoint { addr, key }),
            })
            .collect(),
    )
}

pub(super) fn browse(deadline: Instant, tx: Sender<PeerDiscoveryResult>) -> ResultType<()> {
    let local_id = Config::get_id();
    let interfaces = if_addrs::get_if_addrs()?;
    let daemon = Daemon::new()?;
    let events = daemon.0.browse(SERVICE_TYPE)?;
    let mut resolved = HashMap::new();
    for _ in 0..MAX_DISCOVERY_PACKETS {
        let Some(wait) = deadline.checked_duration_since(Instant::now()) else {
            break;
        };
        match events.recv_timeout(wait) {
            Ok(ServiceEvent::ServiceResolved(service)) => {
                let name = service.get_fullname().to_ascii_lowercase();
                if resolved.len() < MAX_DISCOVERED_PEERS || resolved.contains_key(&name) {
                    if let Some(peers) = resolve(*service, &local_id, &interfaces) {
                        resolved.insert(name, peers);
                    } else {
                        resolved.remove(&name);
                    }
                }
            }
            Ok(ServiceEvent::ServiceRemoved(_, name)) => {
                resolved.remove(&name.to_ascii_lowercase());
            }
            Ok(_) => {}
            Err(_) => break,
        }
    }
    for peer in resolved.into_values().flatten() {
        if tx.blocking_send(peer).is_err() {
            break;
        }
    }
    Ok(())
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;
    use std::{
        net::{IpAddr, TcpListener, TcpStream},
        time::Duration,
    };

    #[test]
    #[ignore = "run with performance/lan_discovery_lab.sh"]
    fn lan_dns_sd_paths() {
        const ID: &str = "camellia-mdns-smoke";
        let mode = std::env::var("CAMELLIA_MDNS_TEST_NETWORK").unwrap();
        let (ipv4, ipv6) = match mode.as_str() {
            "ipv4" | "broadcast" => (true, false),
            "ipv6" => (false, true),
            "dual" => (true, true),
            "blocked" => (false, false),
            _ => panic!("unknown LAN lab profile: {mode}"),
        };
        match std::env::var("CAMELLIA_MDNS_TEST_ROLE").as_deref() {
            Ok("host") => {
                let listener = TcpListener::bind("[::]:0").unwrap();
                let _advertisement =
                    Publisher::new(ID.to_owned(), listener.local_addr().unwrap().port()).unwrap();
                if mode == "broadcast" {
                    use camellia_remote_protocol::config::{keys, BUILTIN_SETTINGS};
                    Config::set_id(ID);
                    BUILTIN_SETTINGS
                        .write()
                        .unwrap()
                        .insert(keys::OPTION_REGISTER_DEVICE.to_owned(), "N".to_owned());
                    Config::set_option("enable-lan-discovery".to_owned(), "Y".to_owned());
                    crate::lan::set_direct_listen_port(listener.local_addr().unwrap().port());
                    crate::common::set_server_running(true);
                    let broadcast = std::thread::spawn(crate::lan::start_listening);
                    assert!(listener.accept().unwrap().1.ip().to_canonical().is_ipv4());
                    crate::common::set_server_running(false);
                    broadcast.join().unwrap().unwrap();
                    return;
                }
                if mode == "blocked" {
                    std::thread::sleep(Duration::from_secs(4));
                } else {
                    let families: Vec<_> = (0..usize::from(ipv4) + usize::from(ipv6))
                        .map(|_| listener.accept().unwrap().1.ip().to_canonical())
                        .collect();
                    assert_eq!(families.iter().any(IpAddr::is_ipv4), ipv4);
                    assert_eq!(families.iter().any(IpAddr::is_ipv6), ipv6);
                }
            }
            Ok("viewer") => {
                let started = Instant::now();
                if mode == "broadcast" {
                    crate::lan::discover().unwrap();
                    let scan_ms = started.elapsed().as_millis();
                    let endpoints = crate::lan::endpoints_for(ID);
                    assert_eq!(endpoints.len(), 1);
                    assert!(endpoints[0].addr.is_ipv4());
                    let dial = Instant::now();
                    TcpStream::connect_timeout(&endpoints[0].addr, Duration::from_secs(1)).unwrap();
                    println!(
                        "LAN {mode} scan_ms={scan_ms} tcp_ms={} ipv4=true",
                        dial.elapsed().as_millis(),
                    );
                    return;
                }
                let (tx, mut rx) = camellia_remote_protocol::tokio::sync::mpsc::channel(64);
                browse(started + Duration::from_secs(3), tx).unwrap();
                let scan_ms = started.elapsed().as_millis();
                let endpoints: Vec<_> = std::iter::from_fn(|| rx.try_recv().ok())
                    .filter(|result| result.peer.id == ID)
                    .filter_map(|result| result.endpoint)
                    .map(|endpoint| endpoint.addr)
                    .collect();
                let v4 = endpoints.iter().find(|addr| addr.is_ipv4());
                let v6 = endpoints.iter().find(|&&addr| {
                    matches!(addr, SocketAddr::V6(addr)
                        if addr.ip().is_unicast_link_local() && addr.scope_id() != 0)
                });
                assert_eq!(v4.is_some(), ipv4, "endpoints: {endpoints:?}");
                assert_eq!(v6.is_some(), ipv6, "endpoints: {endpoints:?}");
                if mode == "blocked" {
                    assert!(endpoints.is_empty(), "{endpoints:?}");
                }
                for addr in [v4, v6].into_iter().flatten() {
                    let dial = Instant::now();
                    TcpStream::connect_timeout(addr, Duration::from_secs(1)).unwrap();
                    println!(
                        "LAN {mode} scan_ms={scan_ms} tcp_ms={} ipv4={}",
                        dial.elapsed().as_millis(),
                        addr.is_ipv4(),
                    );
                }
                if mode == "blocked" {
                    println!("LAN {mode} scan_ms={scan_ms} endpoints=0");
                }
            }
            _ => panic!("set CAMELLIA_MDNS_TEST_ROLE to host or viewer"),
        }
    }
}
