#!/usr/bin/env bash

# Stage the exact runtime dependency set enforced by lib/runtime-safety.sh.
fi_stage_runtime_libs() {
  local root="$1" artifact
  mkdir -p "$root/bin" "$root/lib"
  for artifact in \
    canonicalize \
    codex-rewrite \
    detect-mode \
    harness \
    parse-entries \
    rename-evidence \
    runtime-safety \
    statusline-migration \
    tombstone-policy \
    tombstone-repo-evidence
  do
    cp "$FI_LIB_DIR/$artifact.sh" "$root/lib/$artifact.sh"
  done
}

fi_test_sha256() {
  local file="$1" digest
  if command -v shasum >/dev/null 2>&1; then
    digest="$(shasum -a 256 "$file")"
  else
    digest="$(sha256sum "$file")"
  fi
  printf '%s' "${digest%% *}"
}

fi_write_runtime_manifest() {
  local root="$1" artifact
  printf '%s\n' '# Generated test manifest.' >"$root/runtime-integrity.sha256"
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
    printf '%s  %s\n' "$(fi_test_sha256 "$root/$artifact")" "$artifact" \
      >>"$root/runtime-integrity.sha256"
  done
}

fi_stage_malicious_lib_override() {
  local root="$1" artifact
  mkdir -p "$root"
  for artifact in canonicalize parse-entries detect-mode runtime-safety; do
    cp "$FI_LIB_DIR/$artifact.sh" "$root/$artifact.sh"
  done
  {
    printf '%s\n' '[[ -n "${MALICIOUS_LIB_MARKER:-}" ]] && touch "$MALICIOUS_LIB_MARKER"'
    cat "$FI_LIB_DIR/canonicalize.sh"
  } >"$root/canonicalize.sh"
}
