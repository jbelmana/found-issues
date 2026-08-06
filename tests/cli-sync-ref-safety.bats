#!/usr/bin/env bats

load 'helpers'

setup() {
  fi_setup_tmp
  fi_init_git
  mkdir -p docs
  ORIGINAL_PATH="$PATH"
}

teardown() { fi_teardown_tmp; }

@test "sparse-checkout paths fail open for absence and line probes" {
  mkdir -p included excluded
  printf 'keep\n' >included/keep.ts
  printf 'live\n' >excluded/live.ts
  git add included excluded
  git commit -q -m 'sparse fixture'
  git sparse-checkout init --no-cone
  git sparse-checkout set '/included/'
  [ ! -e excluded/live.ts ]
  cat >docs/found-issues.md <<'EOF'
# found-issues

- [open] 2026-08-05 excluded/live.ts — sparse missing path
- [open] 2026-08-05 excluded/live.ts:1 — sparse in-range line
- [open] 2026-08-05 excluded/live.ts:99 — sparse past-EOF line
EOF

  fi_run sync

  [ "$status" -eq 0 ]
  [ "$(grep -c '^- \[open\]' docs/found-issues.md)" -eq 3 ]
  ! grep -q '^- \[fixed\]' docs/found-issues.md
}

@test "combined skip-worktree and assume-unchanged fails open" {
  mkdir -p src
  printf 'live\n' >src/live.ts
  git add src/live.ts
  git commit -q -m 'index flag fixture'
  git update-index --skip-worktree src/live.ts
  git update-index --assume-unchanged src/live.ts
  [[ "$(git ls-files -v -- src/live.ts)" == s\ * ]]
  rm src/live.ts
  printf '# found-issues\n\n- [open] 2026-08-05 src/live.ts — locally omitted\n' \
    >docs/found-issues.md

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -q '^- \[fixed\]' docs/found-issues.md
}

@test "default ref moving during blob probe fails open" {
  mkdir -p src
  printf 'live\n' >src/live.ts
  git add src/live.ts
  git commit -q -m 'old default'
  old_sha="$(git rev-parse HEAD)"
  git checkout -q -b future
  git rm -q src/live.ts
  git commit -q -m 'future deletion'
  new_sha="$(git rev-parse HEAD)"
  git checkout -q main
  printf '# found-issues\n\n- [open] 2026-08-05 src/live.ts:99 — must remain open\n' \
    >docs/found-issues.md

  shim="$TMP/git-shim"
  mkdir -p "$shim"
  export FI_REAL_GIT="$(command -v git)"
  export FI_MOVE_OLD="$old_sha" FI_MOVE_NEW="$new_sha" FI_MOVE_REPO="$PWD"
  cat >"$shim/git" <<'EOF'
#!/usr/bin/env bash
for arg in "$@"; do
  if [[ "$arg" == "$FI_MOVE_OLD:src/live.ts" ]]; then
    "$FI_REAL_GIT" "$@"
    rc=$?
    "$FI_REAL_GIT" -C "$FI_MOVE_REPO" update-ref refs/heads/main "$FI_MOVE_NEW"
    exit "$rc"
  fi
done
exec "$FI_REAL_GIT" "$@"
EOF
  chmod +x "$shim/git"

  PATH="$shim:$ORIGINAL_PATH" fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -q '^- \[fixed\]' docs/found-issues.md
}

@test "origin HEAD retarget during blob probe fails open" {
  mkdir -p src
  printf 'live\n' >src/live.ts
  git add src/live.ts
  git commit -q -m 'short remote default'
  old_sha="$(git rev-parse HEAD)"
  git checkout -q -b future
  awk 'BEGIN { for (i=1; i<=120; i++) print i }' >src/live.ts
  git add src/live.ts
  git commit -q -m 'future advertised default'
  future_sha="$(git rev-parse HEAD)"
  git checkout -q main
  git remote add origin https://example.invalid/repo.git
  git update-ref refs/remotes/origin/main "$old_sha"
  git update-ref refs/remotes/origin/future "$future_sha"
  git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  printf '# found-issues\n\n- [open] 2026-08-05 src/live.ts:99 — selector may move\n' \
    >docs/found-issues.md

  shim="$TMP/git-shim-retarget"
  mkdir -p "$shim"
  export FI_REAL_GIT="$(command -v git)"
  export FI_OLD_DEFAULT="$old_sha" FI_RETARGET_REPO="$PWD"
  cat >"$shim/git" <<'EOF'
#!/usr/bin/env bash
for arg in "$@"; do
  if [[ "$arg" == "$FI_OLD_DEFAULT:src/live.ts" ]]; then
    "$FI_REAL_GIT" "$@"
    rc=$?
    "$FI_REAL_GIT" -C "$FI_RETARGET_REPO" symbolic-ref \
      refs/remotes/origin/HEAD refs/remotes/origin/future
    exit "$rc"
  fi
done
exec "$FI_REAL_GIT" "$@"
EOF
  chmod +x "$shim/git"

  PATH="$shim:$ORIGINAL_PATH" fi_run sync

  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref refs/remotes/origin/HEAD)" = refs/remotes/origin/future ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -q '^- \[fixed\]' docs/found-issues.md
}

@test "same-name tag cannot shadow the fully-qualified default branch" {
  mkdir -p src
  printf 'one\n' >src/live.ts
  git add src/live.ts
  git commit -q -m 'short tagged snapshot'
  old_sha="$(git rev-parse HEAD)"
  git tag main "$old_sha"
  awk 'BEGIN { for (i=1; i<=120; i++) print i }' >src/live.ts
  git add src/live.ts
  git commit -q -m 'live default branch'
  git checkout -q --detach "$old_sha"
  printf '# found-issues\n\n- [open] 2026-08-05 src/live.ts:99 — branch has line\n' \
    >docs/found-issues.md

  fi_run sync

  [ "$status" -eq 0 ]
  grep -Fq -- '- [open]' docs/found-issues.md
  ! grep -q '^- \[fixed\]' docs/found-issues.md
}
