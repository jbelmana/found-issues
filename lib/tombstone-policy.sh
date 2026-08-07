#!/usr/bin/env bash
# Translate a parsed ledger location into a fail-open tombstone/rename action.
# Requires tombstone-repo-evidence.sh and rename-evidence.sh.

FI_TOMBSTONE_ACTION=""
FI_TOMBSTONE_LABEL=""
FI_TOMBSTONE_RENAME_SOURCE=""
FI_TOMBSTONE_RENAME_TARGET=""

fi_tombstone_reset_result() {
  FI_TOMBSTONE_ACTION=""
  FI_TOMBSTONE_LABEL=""
  FI_TOMBSTONE_RENAME_SOURCE=""
  FI_TOMBSTONE_RENAME_TARGET=""
}

fi_tombstone_path_is_probeable() {
  local path="$1"
  [[ -n "$path" && "$path" != /* && "$path" != "~"* && "$path" != \$* \
    && "$path" != ".." && "$path" != ../* && "$path" != */../* \
    && "$path" != */.. ]] || return 1
  [[ "$path" != *[\*\?]* && "$path" != *\{*\}* \
    && "$path" != *\[*\]* ]] || return 1
  [[ "$path" == */* || "$path" == *.* ]]
}

fi_tombstone_ownership_path() {
  local line="$1" parsed_path="$2" recovered=""
  if [[ "$parsed_path" != *[[:space:]]* ]]; then
    recovered="$(printf '%s' "$line" | sed -E \
      's/^- \[(open|deferred|fixed)\]( \[!\])? [0-9]{4}-[0-9]{2}-[0-9]{2} //')"
    recovered="${recovered%% — *}"
    recovered="${recovered%:[0-9]*}"
    [[ "$recovered" == *[[:space:]]* ]] || recovered=""
  fi
  printf '%s' "${recovered:-$parsed_path}"
}

fi_tombstone_probe_snapshot() {
  local repo_root="$1" ownership_path="$2" entry_line="$3" ref="$4"
  local tree_entry="" tree_rc meta object_mode object_type
  local detected_path="" rename_rc file_lines="" blob_rc
  if fi_tombstone_git_capture tree_entry git -C "$repo_root" ls-tree \
      "$ref" -- "$ownership_path"; then
    tree_rc=0
  else
    tree_rc=$?
  fi
  (( tree_rc == 0 )) || return 0
  if [[ -z "$tree_entry" ]]; then
    set +e
    detected_path="$(cd "$repo_root" \
      && fi_detect_rename "$ownership_path" "$ref")"
    rename_rc=$?
    set -e
    if (( rename_rc == 0 )); then
      FI_TOMBSTONE_ACTION=rename
      FI_TOMBSTONE_RENAME_SOURCE="$ownership_path"
      FI_TOMBSTONE_RENAME_TARGET="$detected_path"
    elif (( rename_rc == 1 )); then
      FI_TOMBSTONE_ACTION=close-candidate
    fi
    return 0
  fi

  meta="${tree_entry%%$'\t'*}"
  object_mode="${meta%% *}"
  object_type="${meta#* }"
  object_type="${object_type%% *}"
  [[ "$object_mode" != "120000" && "$object_type" == "blob" \
    && -n "$entry_line" ]] || return 0
  set +e
  file_lines="$(git -C "$repo_root" show "$ref:$ownership_path" 2>/dev/null \
    | LC_ALL=C awk 'END { print NR }')"
  blob_rc=$?
  set -e
  if (( blob_rc == 0 )) && [[ "$file_lines" =~ ^[0-9]+$ ]] \
      && [[ "$file_lines" -lt "$entry_line" ]]; then
    FI_TOMBSTONE_ACTION=close-candidate
  fi
}

# Populate FI_TOMBSTONE_* globals; an empty action means fail open.
fi_tombstone_evaluate() {
  local raw_entry="$1" parsed_path="$2" entry_line="$3" today="$4"
  local repo_root ownership_path authoritative_ref="" authoritative_default_ref=""
  fi_tombstone_reset_result
  case "$raw_entry" in
    '- [open] [!] '*) return 0 ;;
  esac
  fi_tombstone_path_is_probeable "$parsed_path" || return 0
  repo_root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  ownership_path="$(fi_tombstone_ownership_path "$raw_entry" "$parsed_path")"
  fi_tombstone_authoritative_ref "$repo_root" "$ownership_path" \
    authoritative_ref authoritative_default_ref || return 0
  fi_tombstone_probe_snapshot "$repo_root" "$ownership_path" "$entry_line" \
    "$authoritative_ref"

  if [[ "$FI_TOMBSTONE_ACTION" == close-candidate \
      || "$FI_TOMBSTONE_ACTION" == rename ]]; then
    if ! fi_tombstone_snapshot_is_current "$repo_root" "$authoritative_ref" \
        "$authoritative_default_ref"; then
      fi_tombstone_reset_result
    elif [[ "$FI_TOMBSTONE_ACTION" == close-candidate ]]; then
      FI_TOMBSTONE_ACTION=close
      FI_TOMBSTONE_LABEL="(closure: tombstone) (fixed: $today)"
    fi
  fi
}
