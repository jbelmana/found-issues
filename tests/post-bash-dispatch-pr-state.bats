#!/usr/bin/env bats
# Background sync routing for merge/close/reopen PostToolUse events.

load 'helpers'
load 'runtime-helpers'
load 'post-bash-dispatch-helpers'

setup() { fi_post_dispatch_setup; }
teardown() { fi_post_dispatch_teardown; }

@test "post-pr-state: fires sync on 'gh pr merge'" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'gh pr merge 42 --squash' ''
  [ "$status" -eq 0 ]
  for i in 1 2 3 4 5; do [ -f "$marker" ] && break; sleep 1; done
  [ -f "$marker" ]
}

@test "post-pr-state: fires sync on 'gh pr close'" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'gh pr close 7' ''
  [ "$status" -eq 0 ]
  for i in 1 2 3 4 5; do [ -f "$marker" ] && break; sleep 1; done
  [ -f "$marker" ]
}

@test "post-pr-state: fires sync on 'gh pr reopen'" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'gh pr reopen 7' ''
  [ "$status" -eq 0 ]
  for i in 1 2 3 4 5; do [ -f "$marker" ] && break; sleep 1; done
  [ -f "$marker" ]
}

@test "post-pr-state: fires sync when 'gh pr merge' appears after '&&'" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'git push && gh pr merge --auto' ''
  [ "$status" -eq 0 ]
  for i in 1 2 3 4 5; do [ -f "$marker" ] && break; sleep 1; done
  [ -f "$marker" ]
}

@test "post-pr-state: does NOT fire on 'gh pr create'" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'gh pr create --title foo' ''
  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
}

@test "post-pr-state: does NOT fire on unrelated Bash" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'ls -la' ''
  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
}

@test "post-pr-state: does NOT fire on 'git push'" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook 'git push origin main' ''
  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
}

@test "post-pr-state: substring match avoids false positives ('mergeable' in another arg)" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook "echo 'mergeable status'" ''
  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
}

@test "post-pr-state: respects FOUND_ISSUES_POST_PR_STATE=off" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  export FOUND_ISSUES_POST_PR_STATE=off
  run run_hook 'gh pr merge 42' ''
  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
}

@test "post-pr-state: ignores non-Bash tool events" {
  marker="$TMP/sync-marker"
  export FOUND_ISSUES_AUTOSYNC_CMD="touch '$marker'"
  run run_hook_raw '{"hook_event_name":"PostToolUse","tool_name":"Edit","tool_input":{"file_path":"foo"}}'
  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
}

@test "post-pr-state: default dispatch survives a CLI path containing a space" {
  marker="$TMP/sync-marker"
  runtime="$TMP/spaced dir/runtime"
  fi_stage_runtime_libs "$runtime"
  cat >"$runtime/bin/found-issues" <<MOCK
#!/usr/bin/env bash
[[ "\$1" == "sync" ]] && touch "$marker"
MOCK
  chmod +x "$runtime/bin/found-issues"
  fi_write_runtime_manifest "$runtime"
  export FOUND_ISSUES_BIN="$runtime/bin/found-issues"
  run run_hook 'gh pr merge 12 --squash' ''
  [ "$status" -eq 0 ]
  for i in 1 2 3 4 5; do [ -f "$marker" ] && break; sleep 1; done
  [ -f "$marker" ]
}
