#!/usr/bin/env bash
# Verify local files, publish or replace assets, then verify the downloaded batch.
set -euo pipefail
: "${TAG_NAME:?TAG_NAME is required}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
assets="${1:?Release asset directory is required}"
[[ -d "$assets" && -f "$assets/SHA256SUMS" ]] || exit 1

# Finish validation before --clobber can replace existing downloads.
(cd "$assets" && sha256sum --check --strict SHA256SUMS)
for asset in "$assets"/*; do
  [[ -f "$asset" && ! -L "$asset" ]] || exit 1
  gh attestation verify "$asset" --repo "$GITHUB_REPOSITORY" \
    --signer-workflow "$GITHUB_REPOSITORY/.github/workflows/release.yml" \
    --source-digest "$GITHUB_SHA"
done

if gh release view "$TAG_NAME" --json tagName >/dev/null 2>&1; then
  gh release upload "$TAG_NAME" "$assets"/* --clobber
else
  tag_options=()
  if [[ "${VERIFY_TAG_ALIGNMENT:-false}" == true ]]; then
    tag_options+=(--verify-tag)
  fi
  gh release create "$TAG_NAME" "${tag_options[@]}" --target "$GITHUB_SHA" \
    --draft --latest=false --title "Release $TAG_NAME" --generate-notes "$assets"/*
fi

readback="$(mktemp -d)"
trap 'rm -rf -- "$readback"' EXIT
gh release download "$TAG_NAME" --dir "$readback"
cmp "$assets/SHA256SUMS" "$readback/SHA256SUMS"
(cd "$readback" && sha256sum --check --strict SHA256SUMS)
for asset in "$assets"/*; do
  cmp "$asset" "$readback/$(basename "$asset")"
done

# Remove obsolete files only after the replacement batch has passed readback.
for asset in "$readback"/*; do
  name="$(basename "$asset")"
  if [[ ! -f "$assets/$name" ]]; then
    gh release delete-asset "$TAG_NAME" "$name" --yes
  fi
done
notes_options=()
if [[ -f "$assets/RELEASE-NOTES.md" ]]; then
  notes_options+=(--notes-file "$assets/RELEASE-NOTES.md")
fi
gh release edit "$TAG_NAME" --draft=false --latest=false "${notes_options[@]}"
