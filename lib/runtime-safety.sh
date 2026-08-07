#!/usr/bin/env bash
# Resolve a hook runtime and verify that its executable dependency set matches
# the release manifest. This detects stale, partial, and locally corrupted
# installs; it is a coherence check, not a signature against a hostile writer.

FI_RUNTIME_INTEGRITY_ERROR=""
FI_RUNTIME_ATTESTED_LIB_DIR=""

fi_resolve_executable_file() {
  local candidate="$1" output_var="$2" resolved_path dir base link hops=0
  [[ -n "$candidate" ]] || return 1
  resolved_path="$(command -v "$candidate" 2>/dev/null)" || return 1
  [[ -f "$resolved_path" && -x "$resolved_path" ]] || return 1
  while [[ -L "$resolved_path" && "$hops" -lt 40 ]]; do
    dir="$(cd "$(dirname "$resolved_path")" 2>/dev/null && pwd -P)" || return 1
    link="$(readlink "$resolved_path" 2>/dev/null)" || return 1
    if [[ "$link" == /* ]]; then
      resolved_path="$link"
    else
      resolved_path="$dir/$link"
    fi
    hops=$((hops + 1))
  done
  [[ "$hops" -lt 40 && -f "$resolved_path" && -x "$resolved_path" ]] || return 1
  dir="$(cd "$(dirname "$resolved_path")" 2>/dev/null && pwd -P)" || return 1
  base="$(basename "$resolved_path")"
  printf -v "$output_var" '%s' "$dir/$base"
}

fi_resolve_runtime_candidates() {
  local output_var="$1" candidate resolved=""
  shift
  for candidate in "$@"; do
    if fi_resolve_executable_file "$candidate" resolved; then
      printf -v "$output_var" '%s' "$resolved"
      return 0
    fi
  done
  return 1
}

fi_runtime_integrity_fail() {
  FI_RUNTIME_INTEGRITY_ERROR="$1"
  return 1
}

fi_runtime_sha256() {
  local file="$1" digest
  if command -v shasum >/dev/null 2>&1; then
    digest="$(shasum -a 256 "$file" 2>/dev/null)" || return 1
  elif command -v sha256sum >/dev/null 2>&1; then
    digest="$(sha256sum "$file" 2>/dev/null)" || return 1
  else
    return 1
  fi
  printf '%s' "${digest%% *}"
}

fi_runtime_is_integrity_attested() {
  local runtime="$1" resolved="" bin_dir root manifest artifact
  local expected actual manifest_count expected_count=0
  FI_RUNTIME_INTEGRITY_ERROR=""
  FI_RUNTIME_ATTESTED_LIB_DIR=""
  fi_resolve_executable_file "$runtime" resolved \
    || { fi_runtime_integrity_fail "runtime is not a resolvable executable"; return 1; }
  bin_dir="$(cd "$(dirname "$resolved")" 2>/dev/null && pwd -P)" \
    || { fi_runtime_integrity_fail "runtime directory is inaccessible"; return 1; }
  root="$(cd "$bin_dir/.." 2>/dev/null && pwd -P)" \
    || { fi_runtime_integrity_fail "runtime root is inaccessible"; return 1; }
  [[ "$resolved" == "$root/bin/found-issues" ]] \
    || { fi_runtime_integrity_fail "runtime is outside its installation root"; return 1; }
  manifest="$root/runtime-integrity.sha256"
  [[ -f "$manifest" && ! -L "$manifest" ]] \
    || { fi_runtime_integrity_fail "manifest is missing or is a symlink"; return 1; }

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
    expected_count=$((expected_count + 1))
    [[ -f "$root/$artifact" && ! -L "$root/$artifact" ]] \
      || { fi_runtime_integrity_fail "artifact is missing or is a symlink: $artifact"; return 1; }
    expected="$(LC_ALL=C awk -v wanted="$artifact" \
      'NF == 2 && $2 == wanted { print $1 }' "$manifest" 2>/dev/null)" \
      || { fi_runtime_integrity_fail "manifest cannot be read"; return 1; }
    [[ "$expected" =~ ^[0-9a-f]{64}$ ]] \
      || { fi_runtime_integrity_fail "manifest entry is missing or duplicated: $artifact"; return 1; }
    actual="$(fi_runtime_sha256 "$root/$artifact")" \
      || { fi_runtime_integrity_fail "SHA-256 tool failed: $artifact"; return 1; }
    [[ "$actual" == "$expected" ]] \
      || { fi_runtime_integrity_fail "digest mismatch: $artifact"; return 1; }
  done
  manifest_count="$(LC_ALL=C awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' \
    "$manifest" 2>/dev/null)" \
    || { fi_runtime_integrity_fail "manifest cannot be counted"; return 1; }
  [[ "$manifest_count" -eq "$expected_count" ]] \
    || { fi_runtime_integrity_fail "manifest contains unexpected entries"; return 1; }
  FI_RUNTIME_ATTESTED_LIB_DIR="$root/lib"
}

# Resolve one candidate, attest its complete mutation runtime, and pin the
# verified library root so inherited plugin overrides cannot redirect it.
fi_attest_and_pin_runtime() {
  local output_var="$1" __fi_attested_runtime_candidate=""
  shift
  fi_resolve_runtime_candidates __fi_attested_runtime_candidate "$@" || return 1
  fi_runtime_is_integrity_attested "$__fi_attested_runtime_candidate" || return 1
  printf -v "$output_var" '%s' "$__fi_attested_runtime_candidate"
  FOUND_ISSUES_LIB_DIR="$FI_RUNTIME_ATTESTED_LIB_DIR"
  CLAUDE_PLUGIN_ROOT=""
  export FOUND_ISSUES_LIB_DIR CLAUDE_PLUGIN_ROOT
}
