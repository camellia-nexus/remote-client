//! Bounded, redacted client support bundle exporter (DIAG-001).
//!
//! Provides operational diagnostics collection for `camellia-remote --support-bundle`:
//! - Read-only collection of system information, runtime stats, sanitized configuration audit,
//!   and sanitized recent logs.
//! - Multi-pass secret redaction stripping private keys, passwords, unlock PINs, tokens,
//!   and PII.
//! - Bounded resource caps (max 10 MiB uncompressed, max 2 MiB compressed `.tar.gz`).
//! - Strict Unix permissions (`0600` for archive file, `0700` for temporary directories).
//! - Secondary fail-closed canary scanner scanning the final payload before completion;
//!   the archive is published only after it passes the scan.

use std::{
    fs,
    io::Write,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

use camellia_remote_protocol::{
    anyhow::Context as _,
    bail,
    config::Config,
    observability::{read_diagnostic_tail, sanitize_support_log_line},
    sha2::{Digest, Sha256},
    ResultType,
};
use chrono::Utc;
use serde_derive::{Deserialize, Serialize};

/// Maximum allowed uncompressed diagnostics payload size (10 MiB).
pub const MAX_UNCOMPRESSED_BYTES: usize = 10 * 1024 * 1024;

/// Maximum allowed compressed `.tar.gz` bundle size (2 MiB).
pub const MAX_COMPRESSED_BYTES: usize = 2 * 1024 * 1024;

/// Maximum allowed single log file size read (5 MiB).
pub const MAX_LOG_READ_BYTES: usize = 5 * 1024 * 1024;

/// Known private key canary patterns that must NEVER appear in the final bundle.
pub const CANARY_SECRET_PATTERNS: &[&str] = &[
    "BEGIN PRIVATE KEY",
    "BEGIN OPENSSH PRIVATE KEY",
    "BEGIN RSA PRIVATE KEY",
    "BEGIN EC PRIVATE KEY",
    "BEGIN DSA PRIVATE KEY",
    "BEGIN ENCRYPTED PRIVATE KEY",
];

/// Options configuring the client support bundle export.
#[derive(Debug, Clone, Default)]
pub struct ClientSupportBundleOptions {
    /// Explicit destination path for the output `.tar.gz` archive.
    pub output_path: Option<PathBuf>,
    /// Custom configuration file to audit (defaults to Config::file()).
    pub config_file: Option<PathBuf>,
    /// Custom log directory to inspect (defaults to Config::log_path()).
    pub log_dir: Option<PathBuf>,
    /// Maximum uncompressed bytes limit override (defaults to 10 MiB).
    pub max_uncompressed_bytes: Option<usize>,
    /// Maximum compressed bundle size override (defaults to 2 MiB).
    pub max_compressed_bytes: Option<usize>,
    /// Custom sensitive secret canary strings to detect (for testing and verification).
    pub custom_secret_canaries: Vec<String>,
}

/// Metadata entry for each file included in the support bundle manifest.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BundleFileEntry {
    pub path: String,
    pub size: usize,
    pub sha256: String,
}

/// Manifest structure at the root of the support bundle.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SupportBundleManifest {
    pub manifest_version: String,
    pub collection_timestamp_utc: String,
    pub client_version: String,
    pub files: Vec<BundleFileEntry>,
    pub bundle_sha256: String,
}

/// Export a bounded, redacted operational client support bundle archive.
///
/// Returns the path to the newly created `.tar.gz` archive.
pub fn export_client_support_bundle(
    target_dir: &Path,
    options: &ClientSupportBundleOptions,
) -> ResultType<PathBuf> {
    let uncompressed_limit = options
        .max_uncompressed_bytes
        .unwrap_or(MAX_UNCOMPRESSED_BYTES);
    let compressed_limit = options.max_compressed_bytes.unwrap_or(MAX_COMPRESSED_BYTES);

    // 1. Determine destination path
    let output_archive = if let Some(ref path) = options.output_path {
        path.clone()
    } else {
        let ts = Utc::now().format("%Y%m%d_%H%M%S").to_string();
        target_dir.join(format!("camellia_remote_client_support_bundle_{ts}.tar.gz"))
    };

    // 2. Collect individual bundle components in-memory
    let system_info_bytes = collect_system_info()?;
    let config_audit_bytes = collect_config_audit(options.config_file.as_deref())?;
    let recent_logs_bytes = collect_recent_logs(options.log_dir.as_deref())?;

    // 3. Assemble pre-manifest
    let mut files_to_pack: Vec<(String, Vec<u8>)> = Vec::new();
    files_to_pack.push(("system_info.json".to_string(), system_info_bytes));
    files_to_pack.push(("config_audit.json".to_string(), config_audit_bytes));
    files_to_pack.push(("recent_logs.log".to_string(), recent_logs_bytes));

    let total_uncompressed: usize = files_to_pack.iter().map(|(_, content)| content.len()).sum();
    if total_uncompressed > uncompressed_limit {
        bail!(
            "Total diagnostics payload size ({} bytes) exceeds safety limit ({} bytes)",
            total_uncompressed,
            uncompressed_limit
        );
    }

    // 4. Generate manifest with SHA-256 hashes
    let mut manifest_entries = Vec::new();
    for (name, content) in &files_to_pack {
        let mut hasher = Sha256::new();
        hasher.update(content);
        let hash: String = hasher
            .finalize()
            .iter()
            .map(|b| format!("{:02x}", b))
            .collect();
        manifest_entries.push(BundleFileEntry {
            path: name.clone(),
            size: content.len(),
            sha256: hash,
        });
    }

    let manifest = SupportBundleManifest {
        manifest_version: "1.0.0".to_string(),
        collection_timestamp_utc: Utc::now().to_rfc3339(),
        client_version: crate::VERSION.to_string(),
        files: manifest_entries,
        bundle_sha256: String::new(),
    };

    let manifest_bytes = serde_json::to_vec_pretty(&manifest)
        .context("Failed to serialize support bundle manifest")?;
    files_to_pack.insert(0, ("manifest.json".to_string(), manifest_bytes));

    // 5. Construct Tar archive in-memory
    let tar_bytes = build_tar_archive(&files_to_pack)?;
    if tar_bytes.len() > uncompressed_limit {
        bail!("Uncompressed archive exceeds the {uncompressed_limit} byte limit");
    }
    scan_for_canaries(&tar_bytes, options)?;

    // 6. Compress with gzip (max 2 MiB limit)
    let gzip_bytes = compress_gzip(&tar_bytes).context("Failed to compress support bundle")?;
    if gzip_bytes.len() > compressed_limit {
        bail!(
            "Compressed bundle size ({} bytes) exceeds safety cap ({} bytes)",
            gzip_bytes.len(),
            compressed_limit
        );
    }

    // Publish the complete, verified archive with private permissions.
    write_secure_file(&output_archive, &gzip_bytes)?;

    Ok(output_archive)
}

/// Collect structured sanitized system info.
fn collect_system_info() -> ResultType<Vec<u8>> {
    #[derive(Serialize)]
    struct SystemInfoSnapshot {
        os: String,
        arch: String,
        num_cpus: usize,
        client_version: String,
        timestamp_utc: String,
    }

    let snapshot = SystemInfoSnapshot {
        os: std::env::consts::OS.to_string(),
        arch: std::env::consts::ARCH.to_string(),
        num_cpus: num_cpus::get(),
        client_version: crate::VERSION.to_string(),
        timestamp_utc: Utc::now().to_rfc3339(),
    };

    serde_json::to_vec_pretty(&snapshot).context("Failed to serialize system info")
}

/// Collect and sanitize configuration audit.
fn collect_config_audit(custom_config: Option<&Path>) -> ResultType<Vec<u8>> {
    #[derive(Serialize)]
    struct ConfigAudit {
        config_path_present: bool,
        custom_rendezvous_configured: bool,
        custom_relay_configured: bool,
        api_configured: bool,
        allow_remove: bool,
        enable_record_session: bool,
    }

    let config_path = custom_config
        .map(PathBuf::from)
        .unwrap_or_else(Config::file);

    let audit = ConfigAudit {
        config_path_present: config_path.exists(),
        custom_rendezvous_configured: !Config::get_option("custom-rendezvous-server").is_empty(),
        custom_relay_configured: !Config::get_option("relay-server").is_empty(),
        api_configured: !Config::get_option("api-server").is_empty(),
        allow_remove: Config::get_option("allow-remove") == "Y",
        enable_record_session: Config::get_option("enable-record-session") == "Y",
    };

    serde_json::to_vec_pretty(&audit).context("Failed to serialize config audit")
}

/// Collect recent logs with size bounds and multi-pass redaction.
fn collect_recent_logs(custom_log_dir: Option<&Path>) -> ResultType<Vec<u8>> {
    let log_dir = custom_log_dir
        .map(PathBuf::from)
        .unwrap_or_else(Config::log_path);

    if !log_dir.exists() {
        return Ok(b"# No log directory found\n".to_vec());
    }

    let mut log_files = Vec::new();
    if let Ok(entries) = fs::read_dir(&log_dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().is_some_and(|extension| extension == "log")
                && entry.file_type().is_ok_and(|kind| kind.is_file())
            {
                if let Ok(metadata) = entry.metadata() {
                    log_files.push((
                        path,
                        metadata.modified().unwrap_or(UNIX_EPOCH),
                        metadata.len(),
                    ));
                }
            }
        }
    }
    log_files.sort_by_key(|(_, modified, _)| std::cmp::Reverse(*modified));

    let mut remaining = MAX_LOG_READ_BYTES as u64;
    let mut logs = Vec::new();
    for (path, _, size) in log_files {
        if remaining == 0 {
            break;
        }
        let budget = size.min(remaining);
        if let Ok(tail) = read_diagnostic_tail(&path, budget) {
            remaining -= budget;
            logs.push(tail);
        }
    }
    let mut sanitized = String::new();
    for tail in logs.iter().rev() {
        for line in tail.lines() {
            sanitized.push_str(&sanitize_support_log_line(line));
            sanitized.push('\n');
        }
    }
    Ok(sanitized.into_bytes())
}

/// Scan payload for private keys or sensitive canaries.
fn scan_for_canaries(tar_bytes: &[u8], options: &ClientSupportBundleOptions) -> ResultType<()> {
    let text = String::from_utf8_lossy(tar_bytes);

    for pattern in CANARY_SECRET_PATTERNS {
        if text.contains(pattern) {
            bail!("Canary leak detected: support bundle contains prohibited private key marker '{pattern}'");
        }
    }

    for custom in &options.custom_secret_canaries {
        if !custom.is_empty() && text.contains(custom) {
            bail!("Canary leak detected: support bundle contains a custom sensitive marker");
        }
    }

    Ok(())
}

/// Construct a standard ustar in-memory tar archive.
pub fn build_tar_archive(files: &[(String, Vec<u8>)]) -> ResultType<Vec<u8>> {
    let mut tar = Vec::new();
    let mtime_secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);

    for (name, content) in files {
        let mut header = [0u8; 512];
        let name_bytes = name.as_bytes();
        let copy_len = name_bytes.len().min(100);
        header[..copy_len].copy_from_slice(&name_bytes[..copy_len]);

        // File mode 0600
        header[100..108].copy_from_slice(b"0000600\0");
        // UID / GID 0
        header[108..116].copy_from_slice(b"0000000\0");
        header[116..124].copy_from_slice(b"0000000\0");

        // Size in octal (11 digits + NUL)
        let size_str = format!("{:011o}\0", content.len());
        header[124..136].copy_from_slice(size_str.as_bytes());

        // Mtime in octal
        let mtime_str = format!("{:011o}\0", mtime_secs);
        header[136..148].copy_from_slice(mtime_str.as_bytes());

        // Checksum placeholder
        header[148..156].copy_from_slice(b"        ");
        // Typeflag: regular file ('0')
        header[156] = b'0';

        // Magic "ustar\0" and Version "00"
        header[257..263].copy_from_slice(b"ustar\0");
        header[263..265].copy_from_slice(b"00");

        // Compute checksum treating chksum field as 8 ASCII spaces
        let chksum: u32 = header.iter().map(|&b| b as u32).sum();
        let chksum_str = format!("{:06o}\0 ", chksum);
        header[148..156].copy_from_slice(chksum_str.as_bytes());

        tar.extend_from_slice(&header);
        tar.extend_from_slice(content);
        let pad = (512 - (content.len() % 512)) % 512;
        if pad > 0 {
            tar.resize(tar.len() + pad, 0);
        }
    }

    // Two 512-byte zero blocks at the end of tar archive
    tar.resize(tar.len() + 1024, 0);
    Ok(tar)
}

/// Compress an uncompressed byte buffer using gzip.
pub fn compress_gzip(uncompressed: &[u8]) -> ResultType<Vec<u8>> {
    let mut encoder = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::default());
    encoder.write_all(uncompressed)?;
    Ok(encoder.finish()?)
}

fn write_secure_file(path: &Path, content: &[u8]) -> ResultType<()> {
    let parent = path
        .parent()
        .filter(|path| !path.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    fs::create_dir_all(parent)?;
    let mut file = tempfile::NamedTempFile::new_in(parent)?;
    file.write_all(content)?;
    file.as_file().sync_all()?;
    file.persist_noclobber(path)
        .map_err(|error| error.error)
        .with_context(|| format!("Failed to publish support bundle at {}", path.display()))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Read;

    #[test]
    fn exports_redacted_archive_without_changing_destination() {
        let root = tempfile::tempdir().unwrap();
        let logs = root.path().join("logs");
        let output = root.path().join("output");
        fs::create_dir(&logs).unwrap();
        fs::create_dir(&output).unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&output, fs::Permissions::from_mode(0o750)).unwrap();
        }
        fs::write(
            logs.join("camellia-remote.log"),
            "source=[2001:db8:4::5]:21116 password=first password=second unlock_pin=123456\n",
        )
        .unwrap();

        let destination = output.join("support.tar.gz");
        let options = ClientSupportBundleOptions {
            output_path: Some(destination.clone()),
            log_dir: Some(logs),
            ..Default::default()
        };
        export_client_support_bundle(root.path(), &options).unwrap();
        let original = fs::read(&destination).unwrap();
        assert!(export_client_support_bundle(root.path(), &options).is_err());
        assert_eq!(fs::read(destination).unwrap(), original);

        let mut tar = Vec::new();
        flate2::read::GzDecoder::new(original.as_slice())
            .read_to_end(&mut tar)
            .unwrap();
        let report = String::from_utf8_lossy(&tar);
        assert!(report.contains("[REDACTED]"));
        for sensitive in [
            "password=first",
            "password=second",
            "123456",
            "2001:db8:4::5",
        ] {
            assert!(!report.contains(sensitive));
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(
                fs::metadata(output).unwrap().permissions().mode() & 0o777,
                0o750
            );
        }
    }
}
