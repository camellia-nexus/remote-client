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
Builds run again from the selected workflow source; CI artifacts are not reused.
Pinned dependency resolutions and reviewed build caches are used; reproducible bytes are not guaranteed.

## Repository setup

Use the existing job-scoped GitHub token; no dedicated App or policy token is required.
Protect the default branch and version tags through the repository's normal review policy.
A protected release environment is optional. Keep GitHub immutable releases
disabled when published assets need to be replaced.
Configure optional native signing groups completely, following [release-signing.md](release-signing.md).

## Publication

1. Review the selected source, version and lock files. CI runs independently; successful historical CI is an optional release prerequisite.
2. Review dependency audit warnings, native signing identities, real-device smoke results, and cross-repository compatibility.
3. Choose the workflow ref and optional tag/alignment settings below.
4. Build the listed outputs, verify native signing, and collect distributable artifacts. Publish signing modes and source/CI metadata in `release-metadata.json`, with `SHA256SUMS`.
5. Generate GitHub/Sigstore attestations, revalidate source, and publish or replace the verified asset set. The workflow does not mark a Release as `latest`.

Manual dispatch accepts a branch. The optional `tag` input selects the Release
label; otherwise a tag-triggered run uses its pushed tag and a branch dispatch
uses `v<component version>`. Release labels retain the stable `vMAJOR.MINOR.PATCH`
format. `verify_tag_alignment` defaults to **false**: an existing tag does not
have to identify the build commit or match the component version. Enable it to
require the existing canonical version tag, select that tag as the workflow ref,
and verify its source commit. Component manifests and lock files must still agree.

`verify_ci` defaults to **false**, so queued, cancelled, missing or failed
historical CI does not prevent starting a Release. Enable it only when you want
to require an exact-source successful default-branch `CI / Required` run and
source ancestry. The build/source metadata and attestations record
the actual commit. A missing tag is created at that commit when the Release is
created; an existing Git tag is not moved by the workflow.

```bash
# Default: publish/rebuild from the branch, using the component version as label.
gh workflow run release.yml --ref main
# Optional strict version/tag/source alignment.
gh workflow run release.yml --ref v1.2.3 -f tag=v1.2.3 -F verify_tag_alignment=true
```

Existing draft and published Releases can be rebuilt. Before writing, validate
local checksums and workflow/source-bound attestations. Create a draft for a new
Release, or replace same-named assets with `gh release upload --clobber`. Download
and compare the complete replacement batch, then remove obsolete assets and
publish. Packaged `RELEASE-NOTES.md`, when present, refreshes the Release notes.
Publication jobs for the same Release label are serialized across workflow refs.

An interrupted replacement may leave a partial asset set; fix the cause and
rerun. Tags are not force-moved and deployed container digests are not rewritten.
Keep GitHub immutable releases disabled when replacement is required.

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
Management updates its own `web-client.lock` through a separately reviewed change; prior client push CI is optional.
