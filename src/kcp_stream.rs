use camellia_remote_protocol::{
    anyhow,
    bytes::{Bytes, BytesMut},
    bytes_codec::BytesCodec,
    config, log,
    tcp::{DynTcpStream, FramedStream},
    tokio::{self, net::UdpSocket, sync::mpsc, sync::oneshot},
    tokio_util, ResultType, Stream,
};
use kcp_sys::{
    endpoint::KcpEndpoint,
    ffi_safe::KcpConfig,
    packet_def::{KcpPacket, KcpPacketHeader},
    stream,
};
use std::{net::SocketAddr, sync::Arc};

pub struct KcpStream {
    _endpoint: KcpEndpoint,
    stop_sender: Option<oneshot::Sender<()>>,
}

impl KcpStream {
    fn endpoint() -> KcpEndpoint {
        let mut endpoint = KcpEndpoint::new();
        endpoint.set_kcp_config_factory(Box::new(|conv| KcpConfig {
            sndwnd: Some(128),
            ..KcpConfig::new_turbo(conv)
        }));
        endpoint
    }

    fn create_framed(stream: stream::KcpStream, local_addr: Option<SocketAddr>) -> Stream {
        Stream::Tcp(FramedStream(
            tokio_util::codec::Framed::new(
                DynTcpStream(Box::new(stream)),
                BytesCodec::for_session(),
            ),
            local_addr.unwrap_or(config::Config::get_any_listen_addr(true)),
            None,
            0,
        ))
    }

    pub async fn accept(
        udp_socket: Arc<UdpSocket>,
        timeout: std::time::Duration,
        init_packet: Option<BytesMut>,
    ) -> ResultType<(Self, Stream)> {
        let mut endpoint = Self::endpoint();
        endpoint.run().await;

        let (input, output) = (
            endpoint.input_sender(),
            endpoint
                .output_receiver()
                .ok_or_else(|| anyhow::anyhow!("Failed to get output receiver"))?,
        );
        let (stop_sender, stop_receiver) = oneshot::channel();
        if let Some(packet) = init_packet {
            if packet.len() >= std::mem::size_of::<KcpPacketHeader>() {
                input.send(packet.into()).await?;
            }
        }
        Self::kcp_io(udp_socket.clone(), input, output, stop_receiver).await;

        let conn_id = tokio::time::timeout(timeout, endpoint.accept()).await??;
        if let Some(stream) = stream::KcpStream::new(&endpoint, conn_id) {
            Ok((
                Self {
                    _endpoint: endpoint,
                    stop_sender: Some(stop_sender),
                },
                Self::create_framed(stream, udp_socket.local_addr().ok()),
            ))
        } else {
            Err(anyhow::anyhow!("Failed to create KcpStream"))
        }
    }

    pub async fn connect(
        udp_socket: Arc<UdpSocket>,
        timeout: std::time::Duration,
    ) -> ResultType<(Self, Stream)> {
        let mut endpoint = Self::endpoint();
        endpoint.run().await;

        let (input, output) = (
            endpoint.input_sender(),
            endpoint
                .output_receiver()
                .ok_or_else(|| anyhow::anyhow!("Failed to get output receiver"))?,
        );
        let (stop_sender, stop_receiver) = oneshot::channel();
        Self::kcp_io(udp_socket.clone(), input, output, stop_receiver).await;

        let conn_id = endpoint.connect(timeout, 0, 0, Bytes::new()).await?;
        if let Some(stream) = stream::KcpStream::new(&endpoint, conn_id) {
            Ok((
                Self {
                    _endpoint: endpoint,
                    stop_sender: Some(stop_sender),
                },
                Self::create_framed(stream, udp_socket.local_addr().ok()),
            ))
        } else {
            Err(anyhow::anyhow!("Failed to create KcpStream"))
        }
    }

    async fn kcp_io(
        udp_socket: Arc<UdpSocket>,
        input: mpsc::Sender<KcpPacket>,
        mut output: mpsc::Receiver<KcpPacket>,
        mut stop_receiver: oneshot::Receiver<()>,
    ) {
        let udp = udp_socket.clone();
        tokio::spawn(async move {
            let mut buf = vec![0; 1500];
            let mut inbound = None;
            let mut outbound = BytesMut::new();
            loop {
                tokio::select! {
                    _ = &mut stop_receiver => {
                        log::debug!("KCP io loop received stop signal");
                        break;
                    }
                    _ = input.closed() => break,
                    data = output.recv(), if outbound.is_empty() => {
                        let Some(data) = data else { break };
                        outbound = data.inner();
                    }
                    result = udp.send(&outbound), if !outbound.is_empty() => {
                        if let Err(error) = result {
                            log::debug!("KCP send error: {error}");
                            break;
                        }
                        outbound.clear();
                    }
                    permit = input.reserve(), if inbound.is_some() => {
                        let Ok(permit) = permit else { break };
                        if let Some(packet) = inbound.take() {
                            permit.send(packet);
                        }
                    }
                    result = udp.recv_from(&mut buf), if inbound.is_none() => {
                        match result {
                            Ok((size, _)) => {
                                if size < std::mem::size_of::<KcpPacketHeader>() {
                                    continue;
                                }
                                inbound = Some(BytesMut::from(&buf[..size]).into());
                            }
                            Err(e) => {
                                log::debug!("KCP recv_from error: {:?}", e);
                                break;
                            }
                        }
                    }
                }
            }
        });
    }
}

impl Drop for KcpStream {
    fn drop(&mut self) {
        if let Some(sender) = self.stop_sender.take() {
            let _ = sender.send(());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[tokio::test]
    async fn outgoing_datagrams_progress_with_full_endpoint_input() {
        let socket = Arc::new(UdpSocket::bind("127.0.0.1:0").await.unwrap());
        let peer = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        socket.connect(peer.local_addr().unwrap()).await.unwrap();
        peer.connect(socket.local_addr().unwrap()).await.unwrap();

        let (input, mut drain) = mpsc::channel(1);
        let (send, output) = mpsc::channel(1);
        let (stop, stopped) = oneshot::channel();
        let packet = [0; std::mem::size_of::<KcpPacketHeader>()];
        input
            .send(BytesMut::from(packet.as_slice()).into())
            .await
            .unwrap();
        KcpStream::kcp_io(socket, input, output, stopped).await;

        peer.send(&packet).await.unwrap();
        tokio::time::sleep(Duration::from_millis(20)).await;
        send.send(BytesMut::from(packet.as_slice()).into())
            .await
            .unwrap();
        let mut received = [1; 1500];
        let size = tokio::time::timeout(Duration::from_secs(1), peer.recv(&mut received))
            .await
            .unwrap()
            .unwrap();
        assert_eq!(&received[..size], &packet);
        assert_eq!(drain.len(), 1);
        stop.send(()).unwrap();
        assert!(drain.recv().await.is_some());
    }

    #[tokio::test]
    #[ignore = "use an isolated namespace to compare real TCP and KCP under netem"]
    async fn core_udp_transport_replay() {
        use tokio::{
            net::{TcpListener, TcpStream},
            time::Instant,
        };

        async fn measure(path: &str, mut viewer: Stream, mut host: Stream, setup_ms: u128) {
            let ack = Bytes::from_static(b"received");
            for (size, runs) in [(96, 12), (64 * 1024, 6)] {
                let payload = Bytes::from(vec![42; size]);
                let mut samples = Vec::new();
                for _ in 0..runs {
                    let start = Instant::now();
                    tokio::time::timeout(Duration::from_secs(5), async {
                        tokio::join!(
                            async {
                                viewer.send_bytes(payload.clone()).await.unwrap();
                                let received = viewer.next().await.unwrap().unwrap();
                                assert_eq!(received, ack);
                            },
                            async {
                                let received = host.next().await.unwrap().unwrap();
                                assert_eq!(received, payload);
                                host.send_bytes(ack.clone()).await.unwrap();
                            }
                        );
                    })
                    .await
                    .unwrap();
                    samples.push(start.elapsed().as_millis());
                }
                samples.sort_unstable();
                println!(
                    "transport {path} setup_ms={setup_ms} payload={size} median_ms={} max_ms={}",
                    samples[samples.len() / 2],
                    samples[samples.len() - 1]
                );
            }
        }

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let start = Instant::now();
        let (viewer, host) = tokio::join!(TcpStream::connect(addr), listener.accept());
        let (viewer, host) = (viewer.unwrap(), host.unwrap().0);
        viewer.set_nodelay(true).unwrap();
        host.set_nodelay(true).unwrap();
        let viewer_addr = viewer.local_addr().unwrap();
        measure(
            "TCP",
            Stream::from(viewer, viewer_addr),
            Stream::from(host, addr),
            start.elapsed().as_millis(),
        )
        .await;

        let viewer = Arc::new(UdpSocket::bind("127.0.0.1:0").await.unwrap());
        let host = Arc::new(UdpSocket::bind("127.0.0.1:0").await.unwrap());
        viewer.connect(host.local_addr().unwrap()).await.unwrap();
        host.connect(viewer.local_addr().unwrap()).await.unwrap();
        let start = Instant::now();
        let deadline = Duration::from_secs(5);
        let (viewer, host) = tokio::join!(
            KcpStream::connect(viewer, deadline),
            KcpStream::accept(host, deadline, None),
        );
        let (_viewer_endpoint, viewer) = viewer.unwrap();
        let (_host_endpoint, host) = host.unwrap();
        measure("KCP", viewer, host, start.elapsed().as_millis()).await;
    }
}
