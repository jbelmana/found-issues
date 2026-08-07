#!/usr/bin/env bats

load 'helpers'
load 'runtime-helpers'

setup() { fi_setup_tmp; }
teardown() { fi_teardown_tmp; }

@test "release runtime manifest is current" {
  run bash "$TEST_REPO_ROOT/scripts/generate-runtime-integrity.sh" --check
  [ "$status" -eq 0 ]
  [[ "$output" == *'manifest is current'* ]]
}

@test "runtime attestation accepts the complete repository install" {
  source "$FI_LIB_DIR/runtime-safety.sh"

  fi_runtime_is_integrity_attested "$FI_BIN"

  [ "$FI_RUNTIME_ATTESTED_LIB_DIR" = "$FI_LIB_DIR" ]
  [ -z "$FI_RUNTIME_INTEGRITY_ERROR" ]
}

@test "runtime attestation rejects post-manifest binary tampering" {
  runtime="$TMP/runtime"
  fi_stage_runtime_libs "$runtime"
  cp "$FI_BIN" "$runtime/bin/found-issues"
  chmod +x "$runtime/bin/found-issues"
  fi_write_runtime_manifest "$runtime"
  printf '# post-seal tamper\n' >>"$runtime/bin/found-issues"
  source "$FI_LIB_DIR/runtime-safety.sh"

  ! fi_runtime_is_integrity_attested "$runtime/bin/found-issues"
  [ "$FI_RUNTIME_INTEGRITY_ERROR" = 'digest mismatch: bin/found-issues' ]
}

@test "runtime attestation rejects missing and unexpected manifest entries" {
  runtime="$TMP/runtime"
  fi_stage_runtime_libs "$runtime"
  cp "$FI_BIN" "$runtime/bin/found-issues"
  chmod +x "$runtime/bin/found-issues"
  fi_write_runtime_manifest "$runtime"
  sed '/lib\/tombstone-policy.sh/d' "$runtime/runtime-integrity.sha256" \
    >"$runtime/runtime-integrity.sha256.tmp"
  mv "$runtime/runtime-integrity.sha256.tmp" "$runtime/runtime-integrity.sha256"
  source "$FI_LIB_DIR/runtime-safety.sh"

  ! fi_runtime_is_integrity_attested "$runtime/bin/found-issues"
  [ "$FI_RUNTIME_INTEGRITY_ERROR" = \
    'manifest entry is missing or duplicated: lib/tombstone-policy.sh' ]

  fi_write_runtime_manifest "$runtime"
  printf '# post-seal policy tamper\n' >>"$runtime/lib/tombstone-policy.sh"
  ! fi_runtime_is_integrity_attested "$runtime/bin/found-issues"
  [ "$FI_RUNTIME_INTEGRITY_ERROR" = \
    'digest mismatch: lib/tombstone-policy.sh' ]

  cp "$FI_LIB_DIR/tombstone-policy.sh" "$runtime/lib/tombstone-policy.sh"
  fi_write_runtime_manifest "$runtime"
  printf '%064d  lib/unexpected.sh\n' 0 >>"$runtime/runtime-integrity.sha256"
  ! fi_runtime_is_integrity_attested "$runtime/bin/found-issues"
  [ "$FI_RUNTIME_INTEGRITY_ERROR" = 'manifest contains unexpected entries' ]
}
