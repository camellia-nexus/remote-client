# Client release

```bash
gh workflow run release.yml --ref main -f version=1.2.3
```

Manual Release uses the selected source and the requested version. A pushed `v1.2.3` tag builds version `1.2.3`. Ordinary CI uses the version committed in the source. The same release version flows into the Rust binary, Flutter bundle, native installers and asset names.

## Private repositories

When Protocol is private, set the Client Actions secret `CAMELLIA_SOURCE_READ_TOKEN` to a fine-grained token with **Contents: Read-only** on Client and Protocol. CI, release, performance, and analysis checkouts use it to fetch the recorded submodule revision. Use branches in the private Client repository for changes that need this credential because fork workflows do not receive it by default. On a developer machine, run `gh auth login` and `gh auth setup-git` before `git submodule update --init --recursive`.

Download private release assets with an authenticated account using `gh release download VERSION_TAG --repo OWNER/CLIENT`. Private releases provide checksums, exact-source build metadata, and configured platform signatures. Public releases also provide GitHub attestations. Private CodeQL uploads require GitHub Code Security to be enabled for the repository.

## Supported release outputs

| Platform | Published packages |
| --- | --- |
| Linux x64 | tar.gz, DEB, AppImage; optional verified OpenPGP signatures |
| Windows x64 | ZIP, portable EXE, MSI; optional verified Authenticode |
| macOS universal | ZIP and DMG; ad-hoc, signed, or notarized according to credentials |
| Android ARM64 | APK and AAB; unsigned outputs require signing before installation |
| Web | tar.gz and ZIP |

Windows ARM64 and iOS receive CI/build support but are not packaged by the current release workflow.
Do not promise downloadable packages for those targets.
Builds run again from the selected workflow source; CI artifacts are not reused.
Pinned dependency resolutions and reviewed build caches are used; reproducible bytes are not guaranteed.

Configure native signing as described in [the signing guide](release-signing.md). A same-version rebuild can replace verified assets on an existing Release. Keep that Release mutable when replacement is required. Its build metadata records the actual source commit.

## Verification and deployment

```bash
sha256sum --check SHA256SUMS
# Public releases
gh attestation verify ./PACKAGE --repo OWNER/REPOSITORY \
  --signer-workflow OWNER/REPOSITORY/.github/workflows/release.yml \
  --source-digest FULL_SOURCE_SHA
```

Also verify the platform publisher identity or OpenPGP fingerprint through a separate trusted channel.
Checksums alone do not authenticate a publisher.
The application has no background updater; install the reviewed local package deliberately.
