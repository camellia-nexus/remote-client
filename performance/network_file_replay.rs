use super::*;
use camellia_remote_protocol::{compress, fs as transfer};

pub(super) async fn run(
    peer: &mut Stream,
    interface: &LabInterface,
    hash: Hash,
    sync_dir: &Path,
) -> ResultType<()> {
    let path = sync_dir.join("file-fixture.bin");
    let expected = fs::read(&path)?;
    let mut offset = 0;
    let mut started = None;
    handle_hash(
        interface.get_lch(),
        dynamics::PASSWORD,
        hash,
        interface,
        peer,
    )
    .await;
    tokio::time::timeout(Duration::from_secs(45), async {
        loop {
            let bytes = peer.next().await.context("file transport closed")??;
            match Message::parse_from_bytes(&bytes)?.union {
                Some(message::Union::LoginResponse(reply)) => match reply.union {
                    Some(login_response::Union::PeerInfo(_)) => {
                        let request = transfer::new_send(
                            1,
                            transfer::JobType::Generic,
                            path.to_string_lossy().into_owned(),
                            0,
                            false,
                        );
                        peer.send(&request).await?;
                        started = Some(Instant::now());
                        fs::write(sync_dir.join("file-requested"), b"")?;
                    }
                    other => bail!("fixture file login failed: {other:?}"),
                },
                Some(message::Union::FileResponse(reply)) => match reply.union {
                    Some(file_response::Union::Digest(digest)) => {
                        let mut request = FileTransferSendConfirmRequest {
                            id: digest.id,
                            file_num: digest.file_num,
                            ..Default::default()
                        };
                        request.set_offset_bytes(0);
                        peer.send(&transfer::new_send_confirm(request)).await?;
                    }
                    Some(file_response::Union::Block(block)) => {
                        let decoded;
                        let data = if block.compressed {
                            decoded = compress::decompress(&block.data)?;
                            &decoded[..]
                        } else {
                            &block.data[..]
                        };
                        let end = offset + data.len();
                        assert!(
                            expected.get(offset..end) == Some(data),
                            "fixture file differs at byte {offset}",
                        );
                        offset = end;
                    }
                    Some(file_response::Union::Done(_)) => {
                        assert_eq!(offset, expected.len());
                        println!(
                            "FILE bytes={offset} duration_ms={}",
                            started
                                .context("file completion before request")?
                                .elapsed()
                                .as_millis()
                        );
                        return Ok::<_, camellia_remote_protocol::anyhow::Error>(());
                    }
                    Some(file_response::Union::Error(error)) => {
                        bail!("fixture file job failed: {error:?}")
                    }
                    _ => {}
                },
                Some(message::Union::TestDelay(delay)) if !delay.from_client => {
                    let mut answer = Message::new();
                    answer.set_test_delay(delay);
                    peer.send(&answer).await?;
                }
                _ => {}
            }
        }
    })
    .await??;
    Ok(())
}
