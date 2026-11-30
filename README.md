# Camellia Remote Client

Secure cross-platform remote desktop software for Windows, macOS, Linux, Android, iOS, and Web. The Rust core owns transport, capture, input, clipboard, file transfer, and session security; Flutter provides the user interface.

Use Camellia Remote only on systems you own or are explicitly authorized to administer. Remote access without informed authorization can violate law and privacy.

## Product topology

- [`remote-protocol`](https://github.com/camellia-nexus/remote-protocol): shared wire types, transport helpers, limits, and cryptographic configuration. This repository pins it as a submodule.
- [`remote-server`](https://github.com/camellia-nexus/remote-server): identity/rendezvous and relay services.
- [`remote-management-server`](https://github.com/camellia-nexus/remote-management-server): accounts, devices, policy, audit, plugin signing, and the commit-pinned Web client.

All four repositories start from clean root histories. Camellia Remote is prelaunch: only the current application identifiers and data layout are supported; obsolete development-build data is not migrated. Protocol parsing that remains in the runtime is a network safety/interoperability boundary, not a local data-compatibility promise.


## Nearby devices

For a standalone LAN connection, enable direct IP access and discovery on the
host, then select the device in Nearby Devices. On the first connection, compare
the displayed fingerprint with the host's About page. Desktop video adapts
automatically to the connection and the decoding device.

Video is encrypted by default. On a trusted, directly attached IPv4 LAN, both
native peers can enable **Allow plaintext LAN video** in Security. The session
shows when it has negotiated plaintext video. Login and control continue to use
the encrypted session.

## Development

Validated toolchains are Rust 1.99.1, Flutter 3.44.9, Node.js 24.22.1, and the locked package managers/dependencies in this repository. Apple CI and release builds use the `macos-15` hosted image and its installed Xcode; an exact Xcode version is not currently pinned. Platform builds also require the native SDK, compiler, and vcpkg dependencies declared by CI.
The current Apple deployment baselines are iOS 13.0 and macOS 10.15. The
Apple Silicon slice uses its architecture floor, macOS 11.0, while the
x86_64 slice preserves the 10.15 product baseline. Rust, Flutter/Xcode,
CocoaPods, FFmpeg, and vcpkg derive their applicable minimum from this policy.
If a locked plugin requires a newer OS, raise the relevant baseline everywhere;
the required CI policy check rejects partial drift.

```bash
git submodule update --init --recursive
bash .github/scripts/prepare-dependencies.sh locked
bash .github/scripts/generate-bridge.sh
cargo check --workspace --all-targets --locked
cd flutter
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Windows automation uses current PowerShell Core (`pwsh`), never Windows PowerShell. Packaging and signing commands must run under PowerShell 7.6+.

## Security and data handling

Configure the reviewed Identity, Relay and Management endpoints and matching public key. Use [SECURITY.md](SECURITY.md) to report security issues and [the privacy guide](docs/privacy.md) for data handling and session audit details.

## Management CLI

Use the Client-owned Python package (`uv sync --locked`, then
`uv run --locked camellia-remote-admin --help`). Sources and tests live once in
`tools/admin-cli/`; the former `res/*.py` command paths are removed.
Management control commands expose typed nonzero outcomes, `--json` reports,
explicit `--allow-empty`, and frozen-target confirmation with `--yes`. Numeric
device RIDs/usernames are never guessed to be database identifiers; use
`guid:<identifier>` for strategy-assignment GUID selectors. See the
[CLI outcome contract](docs/admin-cli.md) before unattended administration.

## Release

Run the GitHub Release workflow on the selected revision and enter a version, for example `1.2.3`. A pushed `v1.2.3` tag also builds that version. Verify downloads with the release checksums and the GitHub attestations supplied with public releases. See the [release runbook](docs/releasing.md) and [signing guide](docs/release-signing.md).

## Self-hosting

Deploy the server and management repositories by immutable OCI digest, configure TLS ingress, generate independent high-entropy server/device secrets, and keep database and service keys in encrypted backups. The initial target is single-region 99.9%, RPO ≤ 1 hour, and RTO ≤ 4 hours; those objectives require monitored hourly backups and tested restores, not only source configuration.

Client builds should inject only reviewed identity/relay/API origins and the matching server public key. A production HTTPS Web client must use WSS endpoints on the same trusted origin or an explicitly reviewed origin.

## License and provenance

This repository is licensed under GNU AGPL-3.0-only. Deploying a modified version over a network carries corresponding-source obligations. The exact imported snapshot, normalized repository, and protocol revision are recorded in [SOURCE_PROVENANCE.json](SOURCE_PROVENANCE.json); upstream RustDesk and other third-party copyright and license terms remain applicable as described in [NOTICE](NOTICE).
