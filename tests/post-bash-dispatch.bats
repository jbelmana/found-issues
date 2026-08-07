#!/usr/bin/env bats
# Tests for hooks/post-bash-dispatch.sh — the plugin's single PostToolUse(Bash)
# hook, replacing post-pr-create.sh, post-git-commit.sh, and post-pr-state.sh.
# Routes: gh pr create / git commit (auto-annotate via --hook-auto, surfacing
# only judgment-needed candidates) and gh pr merge|close|reopen (background
# sync, unchanged from the retired post-pr-state.sh).
#
load 'helpers'
load 'runtime-helpers'
load 'post-bash-dispatch-helpers'

setup() { fi_post_dispatch_setup; }
teardown() { fi_post_dispatch_teardown; }

@test "pr create: line-matched entry auto-annotates, one-line report" {
  fi_run log "src/foo.py:42 — null check"
  export GH_MOCK_PR_VIEW=$'7\tsrc/foo.py'
  export GH_MOCK_PR_DIFF='diff --git a/src/foo.py b/src/foo.py\n--- a/src/foo.py\n+++ b/src/foo.py\n@@ -40,6 +40,7 @@\n ctx40\n ctx41\n-old42\n+new42\n+added\n ctx43\n ctx44\n ctx45'
  run run_hook 'gh pr create --fill' 'https://github.com/org/repo/pull/7'
  [ "$status" -eq 0 ]
  grep -q '(PR: org/repo#7)' docs/found-issues.md
  [[ "$output" == *"auto-annotated"* ]]
  [[ "$output" != *"--pick"* ]]
}

@test "pr create: unmatched-line candidates surface with pick instruction" {
  fi_run log "src/foo.py:99 — wrong cast"
  export GH_MOCK_PR_VIEW=$'7\tsrc/foo.py'
  export GH_MOCK_PR_DIFF='diff --git a/src/foo.py b/src/foo.py\n--- a/src/foo.py\n+++ b/src/foo.py\n@@ -40,6 +40,7 @@\n ctx40\n ctx41\n-old42\n+new42\n+added\n ctx43\n ctx44\n ctx45'
  run run_hook 'gh pr create' 'https://github.com/org/repo/pull/7'
  [ "$status" -eq 0 ]
  [[ "$output" == *"found-issues annotate-pr 7 --pick"* ]]
  run grep -q '(PR:' docs/found-issues.md
  [ "$status" -ne 0 ]
}

@test "pr create: FOUND_ISSUES_AUTO_ANNOTATE=off falls back to legacy prompt" {
  export FOUND_ISSUES_AUTO_ANNOTATE=off
  fi_run log "src/foo.py:42 — null check"
  export GH_MOCK_PR_VIEW=$'7\tsrc/foo.py'
  run run_hook 'gh pr create' 'https://github.com/org/repo/pull/7'
  [ "$status" -eq 0 ]
  [[ "$output" == *"/found-issues:annotate-pr 7"* ]]
  run grep -q '(PR:' docs/found-issues.md
  [ "$status" -ne 0 ]
}

@test "git commit: line-matched entry auto-annotates" {
  mkdir -p src
  printf 'l1\nl2\nl3\n' > src/foo.py
  git add -A && git commit -q -m seed
  fi_run log "src/foo.py:2 — bug"
  printf 'l1\nFIX\nl3\n' > src/foo.py
  git add -A && git commit -q -m fix
  run run_hook 'git commit -m fix' ''
  [ "$status" -eq 0 ]
  grep -q '(commit:' docs/found-issues.md
}

@test "git commit: message mentioning gh pr create still triggers commit route" {
  # Regression test for the route-shadow finding: the pr-create route used
  # to match ANY command containing the substring "gh pr create" (even one
  # sitting inside a git commit message) and exit early, so the commit
  # route below it never ran. The routes are now evaluated independently.
  mkdir -p src
  printf 'l1\nl2\nl3\n' > src/foo.py
  git add -A && git commit -q -m seed
  fi_run log "src/foo.py:2 — bug"
  printf 'l1\nFIX\nl3\n' > src/foo.py
  git add -A && git commit -q -m "add gh pr create hook"
  run run_hook 'git commit -m "add gh pr create hook"' ''
  [ "$status" -eq 0 ]
  grep -q '(commit:' docs/found-issues.md
}

@test "chained git commit and gh pr create: both routes annotate independently" {
  mkdir -p src
  printf 'l1\nl2\nl3\n' > src/foo.py
  git add -A && git commit -q -m seed
  fi_run log "src/foo.py:2 — bug"
  fi_run log "src/bar.py:42 — wrong cast"
  printf 'l1\nFIX\nl3\n' > src/foo.py
  git add -A && git commit -q -m fix
  export GH_MOCK_PR_VIEW=$'7\tsrc/bar.py'
  export GH_MOCK_PR_DIFF='diff --git a/src/bar.py b/src/bar.py\n--- a/src/bar.py\n+++ b/src/bar.py\n@@ -40,6 +40,7 @@\n ctx40\n ctx41\n-old42\n+new42\n+added\n ctx43\n ctx44\n ctx45'
  run run_hook 'git commit -m fix && gh pr create' 'https://github.com/org/repo/pull/7'
  [ "$status" -eq 0 ]
  grep -q 'src/foo.py:2 .*(commit:' docs/found-issues.md
  grep -q 'src/bar.py:42 .*(PR: org/repo#7)' docs/found-issues.md
}

@test "merge route non-exclusive: chained git commit and gh pr merge both fire" {
  # Regression test for the second route-shadow finding: the merge/close/
  # reopen route used to exit early (its own `exit 0`) BEFORE the pr-create
  # and git-commit routes, so a chained `git commit -m fix && gh pr merge 7`
  # never reached the commit-annotation route below it. The merge route is
  # now evaluated LAST and no longer exits early, so both the commit
  # annotation and the background sync fire from one combined command.
  mkdir -p src
  printf 'l1\nl2\nl3\n' > src/foo.py
  git add -A && git commit -q -m seed
  fi_run log "src/foo.py:2 — bug"
  printf 'l1\nFIX\nl3\n' > src/foo.py
  git add -A && git commit -q -m fix
  marker="$TMP/sync-ran"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'git commit -m fix && gh pr merge 7 --squash' ''
  [ "$status" -eq 0 ]
  grep -q 'src/foo.py:2 .*(commit:' docs/found-issues.md
  for i in 1 2 3 4 5; do [ -f "$marker" ] && break; sleep 1; done
  [ -f "$marker" ]
}

@test "merge route ordering: autosync snapshot already contains the commit annotation" {
  # Proves the merge route's background sync is spawned AFTER the
  # synchronous commit-annotation route has already written to the ledger,
  # rather than racing it: FOUND_ISSUES_AUTOSYNC_CMD snapshots
  # docs/found-issues.md into a separate file the moment it runs, and that
  # snapshot already shows the (commit:) annotation.
  mkdir -p src
  printf 'l1\nl2\nl3\n' > src/foo.py
  git add -A && git commit -q -m seed
  fi_run log "src/foo.py:2 — bug"
  printf 'l1\nFIX\nl3\n' > src/foo.py
  git add -A && git commit -q -m fix
  snap="$TMP/snap.md"
  export FOUND_ISSUES_AUTOSYNC_CMD="cp '$TMP/docs/found-issues.md' '$snap'"
  run run_hook 'git commit -m fix && gh pr merge 7 --squash' ''
  [ "$status" -eq 0 ]
  for i in 1 2 3 4 5; do [ -f "$snap" ] && break; sleep 1; done
  [ -f "$snap" ]
  grep -q 'src/foo.py:2 .*(commit:' "$snap"
}

@test "missing attested harness fails open before route mutation" {
  fi_run log "src/foo.py:99 — wrong cast"
  export GH_MOCK_PR_VIEW=$'7\tsrc/foo.py'
  export GH_MOCK_PR_DIFF='diff --git a/src/foo.py b/src/foo.py\n--- a/src/foo.py\n+++ b/src/foo.py\n@@ -40,6 +40,7 @@\n ctx40\n ctx41\n-old42\n+new42\n+added\n ctx43\n ctx44\n ctx45'
  local runtime="$TMP/runtime-no-harness"
  fi_stage_runtime_libs "$runtime"
  cp "$FI_BIN" "$runtime/bin/found-issues"
  chmod +x "$runtime/bin/found-issues"
  fi_write_runtime_manifest "$runtime"
  rm "$runtime/lib/harness.sh"
  export FOUND_ISSUES_BIN="$runtime/bin/found-issues"
  run run_hook 'gh pr create' 'https://github.com/org/repo/pull/7'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  ! grep -q '(PR:' docs/found-issues.md
}

@test "unrelated bash command: silent exit 0" {
  run run_hook 'ls -la' ''
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "pr merge: dispatches background sync via FOUND_ISSUES_AUTOSYNC_CMD" {
  marker="$TMP/sync-ran"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'gh pr merge 7 --squash' ''
  [ "$status" -eq 0 ]
  for i in 1 2 3 4 5; do [ -f "$marker" ] && break; sleep 1; done
  [ -f "$marker" ]
}

@test "codex harness: candidate surface is additionalContext JSON" {
  unset CLAUDE_CODE_ENTRYPOINT 2>/dev/null || true
  export PLUGIN_DATA="$TMP/plugdata"
  fi_run log "src/foo.py:99 — wrong cast"
  export GH_MOCK_PR_VIEW=$'7\tsrc/foo.py'
  export GH_MOCK_PR_DIFF='diff --git a/src/foo.py b/src/foo.py\n--- a/src/foo.py\n+++ b/src/foo.py\n@@ -40,6 +40,7 @@\n ctx40\n ctx41\n-old42\n+new42\n+added\n ctx43\n ctx44\n ctx45'
  run run_hook 'gh pr create' 'https://github.com/org/repo/pull/7'
  [ "$status" -eq 0 ]
  # Verified against Codex 0.144.5's PostToolUse hook-output schema (Task 11):
  # additionalContext nests under hookSpecificOutput with hookEventName.
  printf '%s' "$output" | jq -e '.hookSpecificOutput.additionalContext' >/dev/null
  [ "$(printf '%s' "$output" | jq -r '.hookSpecificOutput.hookEventName')" = "PostToolUse" ]
}
