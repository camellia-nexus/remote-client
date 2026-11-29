use super::{
    clamp_utf8, LanEndpoint, PeerDiscoveryResult, MAX_DISCOVERED_PEERS, MAX_DISCOVERY_PACKETS,
    MAX_ENDPOINTS_PER_PEER, MAX_HOSTNAME_LEN, MAX_PEER_ID_LEN, MAX_PLATFORM_LEN,
};
use camellia_remote_protocol::{
    config::{Config, DiscoveryPeer},
    crypto::sign,
    sha2::{Digest, Sha256},
    tokio::sync::mpsc::Sender,
    whoami, ResultType,
};
use if_addrs::{IfAddr, Interface};
use mdns_sd::{ResolvedService, ScopedIp, ServiceDaemon, ServiceEvent, ServiceInfo};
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

pub(crate) struct Publisher {
    daemon: Daemon,
    fullname: String,
    pub(crate) id: String,
}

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
        net::{TcpListener, TcpStream},
        time::Duration,
    };

    #[test]
    #[ignore = "run in two connected, isolated IPv6 network namespaces"]
    fn lan_dns_sd_ipv6() {
        const ID: &str = "camellia-mdns-smoke";
        match std::env::var("CAMELLIA_MDNS_TEST_ROLE").as_deref() {
            Ok("host") => {
                let listener = TcpListener::bind("[::]:0").unwrap();
                let _advertisement =
                    Publisher::new(ID.to_owned(), listener.local_addr().unwrap().port()).unwrap();
                let (_, remote) = listener.accept().unwrap();
                assert!(remote.ip().is_ipv6());
            }
            Ok("viewer") => {
                let (tx, mut rx) = camellia_remote_protocol::tokio::sync::mpsc::channel(64);
                browse(Instant::now() + Duration::from_secs(3), tx).unwrap();
                let candidate = std::iter::from_fn(|| rx.try_recv().ok())
                    .filter(|result| result.peer.id == ID)
                    .filter_map(|result| result.endpoint)
                    .find(|endpoint| {
                        matches!(endpoint.addr, SocketAddr::V6(addr)
                        if addr.ip().is_unicast_link_local() && addr.scope_id() != 0)
                    })
                    .expect("the IPv6 candidate must preserve the receiving interface scope");
                TcpStream::connect_timeout(&candidate.addr, Duration::from_secs(1)).unwrap();
            }
            _ => panic!("set CAMELLIA_MDNS_TEST_ROLE to host or viewer"),
        }
    }
}
