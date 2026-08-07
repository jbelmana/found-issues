#!/usr/bin/env bash

HOOK="$TEST_REPO_ROOT/hooks/post-bash-dispatch.sh"

fi_post_dispatch_setup() {
  fi_setup_tmp
  fi_init_git
  fi_init_github_repo "org/repo"
  fi_use_gh_shim
  export GH_MOCK_REPO_VIEW='{"nameWithOwner":"org/repo"}'
  export FOUND_ISSUES_BIN="$FI_BIN"
  export CLAUDE_CODE_ENTRYPOINT=cli
}

fi_post_dispatch_teardown() { fi_teardown_tmp; }

payload() {
  jq -nc --arg c "$1" --arg s "$2" \
    '{tool_name:"Bash", tool_input:{command:$c}, tool_response:{stdout:$s, exit_code:"0"}}'
}

run_hook() { payload "$1" "${2:-}" | "$HOOK"; }

run_hook_raw() { printf '%s' "$1" | "$HOOK"; }
