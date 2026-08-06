#!/usr/bin/env bats

load 'helpers'

setup() {
  fi_setup_tmp
  fi_init_git
}

teardown() { fi_teardown_tmp; }

@test "sync --help is non-mutating and unknown arguments are rejected" {
  mkdir -p docs
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 src/missing.ts:1 — arguments must not execute sync
EOF
  before="$(shasum -a 256 docs/found-issues.md)"

  fi_run sync --help
  [ "$status" -eq 0 ]
  [[ "$output" == *'Usage: found-issues sync'* ]]
  [ "$(shasum -a 256 docs/found-issues.md)" = "$before" ]

  fi_run sync --invalid
  [ "$status" -eq 2 ]
  [ "$(shasum -a 256 docs/found-issues.md)" = "$before" ]
}

@test "sync: tracked existing symlink past EOF remains open" {
  mkdir -p src docs
  printf 'target line\n' >src/target.ts
  ln -s target.ts src/existing-link.ts
  git add src/target.ts src/existing-link.ts
  git commit -q -m 'add symlink fixture'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 src/existing-link.ts:99 — link payload is not source evidence
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}

@test "sync: tracked broken symlink remains open" {
  mkdir -p src docs
  ln -s absent-target.ts src/broken-link.ts
  git add src/broken-link.ts
  git commit -q -m 'add broken-symlink fixture'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 src/broken-link.ts:1 — broken target is not deletion evidence
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}

@test "sync: Git operational errors fail open" {
  mkdir -p src docs "$TMP/git-shim"
  printf 'tracked\n' >src/removed.ts
  git add src/removed.ts
  git commit -q -m 'add error fixture'
  git rm -q src/removed.ts
  git commit -q -m 'remove error fixture'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 src/removed.ts:1 — Git errors cannot prove closure
EOF
  real_git="$(command -v git)"
  cat >"$TMP/git-shim/git" <<EOF
#!/usr/bin/env bash
for arg in "\$@"; do
  [[ "\$arg" == "check-ignore" ]] && exit 128
done
exec "$real_git" "\$@"
EOF
  chmod +x "$TMP/git-shim/git"

  PATH="$TMP/git-shim:$PATH" fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}
