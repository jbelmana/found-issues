#!/usr/bin/env bats

load 'helpers'

setup() {
  fi_setup_tmp
  fi_init_git
}

teardown() { fi_teardown_tmp; }

@test "sync: critical missing paths require explicit closure" {
  mkdir -p src docs
  touch src/removed.ts
  git add src/removed.ts
  git commit -q -m 'add critical deletion fixture'
  git rm -q src/removed.ts
  git commit -q -m 'delete critical fixture'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] [!] 2026-08-05 src/removed.ts:7 — critical defect still needs verification
- [open] 2026-08-05 src/removed.ts:8 — symptom contains a literal [!] token only
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open] [!]' docs/found-issues.md
  grep -Fq -- '- [fixed] 2026-08-05 src/removed.ts:8' docs/found-issues.md
  [ "$(grep -Fc '(closure: tombstone)' docs/found-issues.md)" -eq 1 ]
}

@test "sync: critical past-EOF paths require explicit closure" {
  mkdir -p src docs
  printf 'one line\n' >src/short.ts
  git add src/short.ts
  git commit -q -m 'add critical fixture'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] [!] 2026-08-05 src/short.ts:99 — critical line movement needs verification
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open] [!]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}

@test "sync: ignored child-repository paths fail open" {
  printf 'nested-service/\n' >.gitignore
  git add .gitignore
  git commit -q -m 'ignore nested service'
  mkdir -p nested-service/src docs
  git -C nested-service init -q -b main
  git -C nested-service config user.email test@example.com
  git -C nested-service config user.name Test
  printf 'live\n' >nested-service/src/live.ts
  git -C nested-service add src/live.ts
  git -C nested-service commit -q -m 'child fixture'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 nested-service/src/live.ts:99 — child checkout is not parent evidence
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}

@test "sync: nonignored nested-repository paths fail open" {
  mkdir -p child/src docs
  git -C child init -q -b main
  git -C child config user.email test@example.com
  git -C child config user.name Test
  printf 'one line\n' >child/src/live.ts
  git -C child add src/live.ts
  git -C child commit -q -m 'child main'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 child/src/live.ts:99 — child line count is not parent evidence
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}

@test "sync: feature-branch deletion is not default-branch evidence" {
  mkdir -p src docs
  printf 'main line\n' >src/live.ts
  git add src/live.ts
  git commit -q -m 'add main fixture'
  git checkout -q -b feature
  git rm -q src/live.ts
  git commit -q -m 'delete on feature only'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 src/live.ts:1 — feature deletion is not merged evidence
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}

@test "sync: dirty deletion and shortening are not closure evidence" {
  mkdir -p src docs
  printf 'one\ntwo\nthree\n' >src/live.ts
  git add src/live.ts
  git commit -q -m 'add dirty fixture'
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 src/live.ts:3 — dirty worktree must fail open
EOF

  printf 'one\n' >src/live.ts
  fi_run sync
  grep -Fq -- '- [open]' docs/found-issues.md

  rm src/live.ts
  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -Fq '(closure: tombstone)' docs/found-issues.md
}
