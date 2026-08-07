#!/usr/bin/env bash
# Establish immutable, repository-owned evidence for automatic tombstones.
# Every uncertain Git or worktree state fails open.

fi_tombstone_git_capture() {
  local output_var="$1" __fi_git_capture_value rc
  shift
  set +e
  __fi_git_capture_value="$("$@" 2>/dev/null)"
  rc=$?
  set -e
  printf -v "$output_var" '%s' "$__fi_git_capture_value"
  return "$rc"
}

# Resolve the advertised default branch to a fully qualified ref.
fi_tombstone_default_ref() {
  local repo_root="$1" output_var="${2:-}"
  local remotes="" remote __fi_default_ref_value="" rc has_origin=0
  fi_tombstone_git_capture remotes git -C "$repo_root" remote || return 1
  while IFS= read -r remote; do
    [[ "$remote" == "origin" ]] && has_origin=1
  done <<<"$remotes"
  if (( has_origin == 1 )); then
    fi_tombstone_git_capture __fi_default_ref_value git -C "$repo_root" symbolic-ref \
      refs/remotes/origin/HEAD || return 1
    [[ "$__fi_default_ref_value" == refs/remotes/origin/* ]] || return 1
  else
    set +e
    git -C "$repo_root" show-ref --verify --quiet refs/heads/main
    rc=$?
    set -e
    if (( rc == 0 )); then
      __fi_default_ref_value=refs/heads/main
    elif (( rc == 1 )); then
      git -C "$repo_root" show-ref --verify --quiet refs/heads/master \
        || return 1
      __fi_default_ref_value=refs/heads/master
    else
      return 1
    fi
  fi
  if [[ -n "$output_var" ]]; then
    printf -v "$output_var" '%s' "$__fi_default_ref_value"
  else
    printf '%s' "$__fi_default_ref_value"
  fi
}

# Confirm that both mutable selectors still name the pinned commit.
fi_tombstone_snapshot_is_current() {
  local repo_root="$1" expected_sha="$2" default_ref="$3"
  local current_ref="" head_sha="" ref_sha=""
  fi_tombstone_default_ref "$repo_root" current_ref || return 1
  [[ "$current_ref" == "$default_ref" ]] || return 1
  fi_tombstone_git_capture head_sha git -C "$repo_root" rev-parse \
    --verify 'HEAD^{commit}' || return 1
  fi_tombstone_git_capture ref_sha git -C "$repo_root" rev-parse \
    --verify "$default_ref^{commit}" || return 1
  [[ "$head_sha" == "$expected_sha" && "$ref_sha" == "$expected_sha" ]]
}

fi_tombstone_path_is_repo_owned() {
  local repo_root="$1" rel_path="$2" ancestor rc
  set +e
  git -C "$repo_root" check-ignore -q -- "$rel_path" 2>/dev/null
  rc=$?
  set -e
  (( rc == 1 )) || return 1

  ancestor="$repo_root/$rel_path"
  while [[ "$ancestor" != "$repo_root" && "$ancestor" != "/" ]]; do
    ancestor="$(dirname "$ancestor")"
    if [[ "$ancestor" != "$repo_root" && -e "$ancestor/.git" ]]; then
      return 1
    fi
  done
}

fi_tombstone_checkout_allows_probe() {
  local repo_root="$1" rel_path="$2"
  local sparse="" index_state="" path_status="" rc
  if fi_tombstone_git_capture sparse git -C "$repo_root" config --bool \
      --get core.sparseCheckout; then
    [[ "$sparse" == "false" ]] || return 1
  else
    rc=$?
    (( rc == 1 )) || return 1
  fi
  fi_tombstone_git_capture index_state git -C "$repo_root" ls-files -v \
    -- "$rel_path" || return 1
  [[ "$index_state" != [Ss]\ * ]] || return 1
  fi_tombstone_git_capture path_status git -C "$repo_root" status \
    --porcelain --untracked-files=normal -- "$rel_path" || return 1
  [[ -z "$path_status" ]]
}

# Pin the only snapshot that may justify an automatic tombstone.
fi_tombstone_authoritative_ref() {
  local repo_root="$1" rel_path="$2"
  local sha_output_var="${3:-}" ref_output_var="${4:-}"
  local default_ref="" default_sha="" head_sha="" path_history=""
  local tree_entry="" meta default_mode

  fi_tombstone_path_is_repo_owned "$repo_root" "$rel_path" || return 1
  fi_tombstone_default_ref "$repo_root" default_ref || return 1
  fi_tombstone_git_capture default_sha git -C "$repo_root" rev-parse \
    --verify "$default_ref^{commit}" || return 1
  [[ "$default_sha" =~ ^[0-9a-fA-F]{40,64}$ ]] || return 1
  fi_tombstone_git_capture head_sha git -C "$repo_root" rev-parse \
    --verify 'HEAD^{commit}' || return 1
  [[ "$head_sha" == "$default_sha" ]] || return 1
  fi_tombstone_checkout_allows_probe "$repo_root" "$rel_path" || return 1

  fi_tombstone_git_capture path_history git -C "$repo_root" log \
    "$default_sha" --format=%H -1 -- "$rel_path" || return 1
  [[ -n "$path_history" ]] || return 1
  fi_tombstone_git_capture tree_entry git -C "$repo_root" ls-tree \
    "$default_sha" -- "$rel_path" || return 1
  if [[ -n "$tree_entry" ]]; then
    meta="${tree_entry%%$'\t'*}"
    default_mode="${meta%% *}"
    [[ "$default_mode" != "120000" ]] || return 1
  fi
  fi_tombstone_snapshot_is_current "$repo_root" "$default_sha" "$default_ref" \
    || return 1

  if [[ -n "$sha_output_var" && -n "$ref_output_var" ]]; then
    printf -v "$sha_output_var" '%s' "$default_sha"
    printf -v "$ref_output_var" '%s' "$default_ref"
  else
    printf '%s' "$default_sha"
  fi
}
