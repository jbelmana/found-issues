#!/usr/bin/env bash
# Generate or verify the release-coherence digest manifest.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
manifest="$repo_root/runtime-integrity.sha256"
mode="${1:-write}"
if [[ "$mode" != "write" && "$mode" != "--check" ]]; then
  printf 'Usage: %s [--check]\n' "${0##*/}" >&2
  exit 2
fi

tmp="$(mktemp "${TMPDIR:-/tmp}/found-issues-integrity.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
printf '%s\n' '# Generated release-coherence manifest. Paths are repository-relative.' >"$tmp"

sha256_file() {
  local file="$1" digest
  if command -v shasum >/dev/null 2>&1; then
    digest="$(shasum -a 256 "$file")"
  elif command -v sha256sum >/dev/null 2>&1; then
    digest="$(sha256sum "$file")"
  else
    printf 'No SHA-256 tool found (need shasum or sha256sum).\n' >&2
    return 1
  fi
  printf '%s' "${digest%% *}"
}

for artifact in \
  bin/found-issues \
  lib/canonicalize.sh \
  lib/codex-rewrite.sh \
  lib/detect-mode.sh \
  lib/harness.sh \
  lib/parse-entries.sh \
  lib/rename-evidence.sh \
  lib/runtime-safety.sh \
  lib/statusline-migration.sh \
  lib/tombstone-policy.sh \
  lib/tombstone-repo-evidence.sh
do
  [[ -f "$repo_root/$artifact" && ! -L "$repo_root/$artifact" ]] || {
    printf 'Missing regular release artifact: %s\n' "$artifact" >&2
    exit 1
  }
  printf '%s  %s\n' "$(sha256_file "$repo_root/$artifact")" "$artifact" >>"$tmp"
done

if [[ "$mode" == "--check" ]]; then
  if ! cmp -s "$tmp" "$manifest"; then
    printf 'runtime-integrity.sha256 is stale; regenerate it with:\n' >&2
    printf '  bash scripts/generate-runtime-integrity.sh\n' >&2
    exit 1
  fi
  printf 'runtime integrity manifest is current.\n'
else
  mv "$tmp" "$manifest"
  trap - EXIT
  printf 'wrote %s\n' "$manifest"
fi
