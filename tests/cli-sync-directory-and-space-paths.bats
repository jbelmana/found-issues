#!/usr/bin/env bats
# Directory and space-containing path coverage for `found-issues sync`.

load 'helpers'

setup() {
  fi_setup_tmp
  fi_init_git
}

teardown() {
  fi_teardown_tmp
}

# An entry can cite a directory (.git/worktrees, src/utils). The old probe used
# [[ ! -f ]], so an existing directory read as "file missing" and sync
# tombstoned the entry on every pass.
@test "sync: never tombstones an entry whose path is an existing directory" {
  mkdir -p .git/worktrees
  fi_run log ".git/worktrees — orphaned worktree registration left by ended session"
  fi_run sync
  [ "$status" -eq 0 ]
  grep -q '^- \[open\].*\.git/worktrees' docs/found-issues.md
  ! grep -q 'closure: tombstone' docs/found-issues.md
}

@test "sync: existing directory cited with a line number is not line-probed" {
  mkdir -p src/utils
  fi_run log "src/utils:3 — dead module tree"
  fi_run sync
  [ "$status" -eq 0 ]
  grep -q '^- \[open\].*src/utils:3' docs/found-issues.md
  ! grep -q 'closure: tombstone' docs/found-issues.md
}

# A whitespace-token parser used to reduce a path such as
# "docs/handoff/HO production env setup.md" to the nonexistent
# "docs/handoff/HO", causing a false tombstone.
@test "sync: never tombstones an entry whose path contains spaces" {
  mkdir -p "docs/handoff"
  printf 'line\n%.0s' $(seq 1 20) > "docs/handoff/HO production env setup.md"
  fi_run log "docs/handoff/HO production env setup.md:12 — token committed in plaintext"
  fi_run sync
  [ "$status" -eq 0 ]
  grep -q '^- \[open\].*HO production env setup\.md' docs/found-issues.md
  ! grep -q 'closure: tombstone' docs/found-issues.md
}

@test "sync: spaced path that is genuinely missing still tombstones" {
  mkdir -p "docs/handoff"
  printf 'removed\n' > "docs/handoff/absent report file.md"
  git add "docs/handoff/absent report file.md"
  git commit -q -m 'add spaced missing fixture'
  git rm -q "docs/handoff/absent report file.md"
  git commit -q -m 'remove spaced missing fixture'
  fi_run log "docs/handoff/absent report file.md:3 — cites a file that does not exist"
  fi_run sync
  [ "$status" -eq 0 ]
  grep -q 'closure: tombstone' docs/found-issues.md
}

@test "sync: existing directory whose path contains spaces is not tombstoned" {
  mkdir -p "src/legacy modules"
  fi_run log "src/legacy modules — dead tree pending deletion"
  fi_run sync
  [ "$status" -eq 0 ]
  grep -q '^- \[open\].*legacy modules' docs/found-issues.md
  ! grep -q 'closure: tombstone' docs/found-issues.md
}
