# Release policy

The executable release definition is [.github/workflows/release.yml](../.github/workflows/release.yml).
Versions come from the root manifest and must match the lock and Flutter metadata.
There is no Release Manager, release App, generated version PR, or automatic Management lock PR in this repository.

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
Builds run again from the exact tagged source; CI artifacts are not reused.
Pinned dependency resolutions and reviewed build caches are used; reproducible bytes are not guaranteed.

## Repository setup

Use the existing job-scoped GitHub token; no dedicated App or policy token is required.
Protect the default branch and version tags through the repository's normal review policy.
GitHub immutable releases and a protected release environment are optional enhancements;
they are not prerequisites for running this workflow.
Configure optional native signing groups completely, following [release-signing.md](release-signing.md).

## Publication

1. Review the version change and lock files, merge to the default branch, and wait for a successful exact-commit `CI / Required` run.
2. Review dependency audit warnings, native signing identities, real-device smoke results, and cross-repository compatibility.
3. Create the existing canonical tag `vMAJOR.MINOR.PATCH` at that exact commit. A manual dispatch must select the same tag; branch dispatch and a mismatched optional tag input are rejected.
4. The workflow verifies tag/source/default-branch ancestry, successful CI, and absence of any existing Release for that tag.
5. Build all outputs in the table, verify native signing, collect only distributable artifacts, and reject empty files, missing platforms, and duplicate names. Publish native signing modes and source/CI metadata in `release-metadata.json`, with `SHA256SUMS`.
6. Generate GitHub/Sigstore build attestations, repeat source authorization, and upload to a new draft. Download every asset, compare bytes/checksums, and verify the workflow/source-bound attestations before publication.
7. Publish the verified draft. The workflow does not move `latest`; GitHub locks assets automatically if repository immutability is enabled.

Existing drafts and published Releases are never overwritten. Investigate partial publication before deciding on a new reviewed version; a rerun cannot silently replace assets or move tags.

## Verification and deployment

```bash
sha256sum --check SHA256SUMS
gh attestation verify ./PACKAGE --repo OWNER/REPOSITORY \
  --signer-workflow OWNER/REPOSITORY/.github/workflows/release.yml \
  --source-digest FULL_SOURCE_SHA
```

Also verify the platform publisher identity or OpenPGP fingerprint through a separate trusted channel.
Checksums alone do not authenticate a publisher.
The application has no background updater; install the reviewed local package deliberately.
Management updates its own `web-client.lock` through a separately reviewed change after the chosen client commit passes push CI.
