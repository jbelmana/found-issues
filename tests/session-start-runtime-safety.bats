#!/usr/bin/env bats

load 'helpers'
load 'runtime-helpers'

setup() {
  fi_setup_tmp
  fi_init_git
  mkdir -p docs
  printf '# found-issues\n\n- [open] [!] 2026-08-05 src/missing.ts:1 — still open\n' \
    >docs/found-issues.md
  HOOK="$TEST_REPO_ROOT/hooks/session-start.sh"
}

teardown() { fi_teardown_tmp; }

@test "session-start skips sync when the resolved binary lacks a manifest" {
  unsafe_root="$TMP/unsafe"
  marker="$TMP/sync-ran"
  mkdir -p "$unsafe_root/bin"
  cat >"$unsafe_root/bin/found-issues" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == "sync" ]] && touch "$SYNC_MARKER"
EOF
  chmod +x "$unsafe_root/bin/found-issues"

  FOUND_ISSUES_BIN="$unsafe_root/bin/found-issues" SYNC_MARKER="$marker" \
    run bash "$HOOK" </dev/null

  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
  [[ "$output" == *'SessionStart sync skipped'* ]]
  grep -Fq -- '- [open] [!]' docs/found-issues.md
}

@test "session-start permits sync through the guarded runtime" {
  FOUND_ISSUES_BIN="$FI_BIN" run bash "$HOOK" </dev/null

  [ "$status" -eq 0 ]
  [[ "$output" != *'SessionStart sync skipped'* ]]
  grep -Fq -- '- [open] [!]' docs/found-issues.md
}

@test "session-start rejects marker-preserving runtime corruption" {
  runtime="$TMP/corrupt-runtime"
  marker="$TMP/sync-ran"
  fi_stage_runtime_libs "$runtime"
  cat >"$runtime/bin/found-issues" <<'EOF'
#!/usr/bin/env bash
# fi_tombstone_authoritative_ref
# ls-tree "$authoritative_ref" -- "$ownership_path"
[[ "${1:-}" == "sync" ]] && touch "$SYNC_MARKER"
EOF
  chmod +x "$runtime/bin/found-issues"
  fi_write_runtime_manifest "$runtime"
  printf '# marker-preserving corruption\n' >>"$runtime/bin/found-issues"

  FOUND_ISSUES_BIN="$runtime/bin/found-issues" SYNC_MARKER="$marker" \
    run bash "$HOOK" </dev/null

  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
  [[ "$output" == *'digest mismatch: bin/found-issues'* ]]
}

@test "session-start ignores inherited runtime library overrides" {
  malicious="$TMP/malicious-lib"
  marker="$TMP/malicious-lib-sourced"
  fi_stage_malicious_lib_override "$malicious"

  FOUND_ISSUES_BIN="$FI_BIN" FOUND_ISSUES_LIB_DIR="$malicious" \
    MALICIOUS_LIB_MARKER="$marker" run bash "$HOOK" </dev/null

  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
  [[ "$output" != *'SessionStart sync skipped'* ]]
  grep -Fq -- '- [open] [!]' docs/found-issues.md
}
