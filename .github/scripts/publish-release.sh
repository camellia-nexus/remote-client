#!/usr/bin/env bash
# Upload once to a draft, verify every byte, then publish the release.
set -euo pipefail
: "${TAG_NAME:?TAG_NAME is required}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"
assets="${1:?Release asset directory is required}"
[[ -d "$assets" && -f "$assets/SHA256SUMS" ]] || exit 1
readback="$(mktemp -d)"
trap 'rm -rf -- "$readback"' EXIT
gh release create "$TAG_NAME" --verify-tag --target "$GITHUB_SHA" \
  --draft --latest=false --title "Release $TAG_NAME" --generate-notes "$assets"/*
gh release download "$TAG_NAME" --dir "$readback"
cmp "$assets/SHA256SUMS" "$readback/SHA256SUMS"
(cd "$readback" && sha256sum --check --strict SHA256SUMS)
for asset in "$assets"/*; do
  [[ -f "$asset" && ! -L "$asset" ]] || exit 1
  cmp "$asset" "$readback/$(basename "$asset")"
  gh attestation verify "$asset" --repo "$GITHUB_REPOSITORY" \
    --signer-workflow "$GITHUB_REPOSITORY/.github/workflows/release.yml" \
    --source-digest "$GITHUB_SHA"
done
gh release edit "$TAG_NAME" --draft=false --latest=false
