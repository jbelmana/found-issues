#!/usr/bin/env bash
# Resolve rename chains against an immutable Git history ref.
# Sourced by bin/found-issues; defines functions only.

# Print the final rename target when it is a regular blob at history_ref.
# Returns 1 when no live rename target exists and 2 when Git cannot answer.
fi_detect_rename() {
  local old_path="$1" history_ref="${2:-HEAD}"
  local renames rc
  set +e
  renames="$(git log "$history_ref" --diff-filter=R -M --name-status \
    --pretty=format: 2>/dev/null \
    | awk -F'\t' '/^R[0-9]+\t/ { print $2 "\t" $3 }')"
  rc=$?
  set -e
  (( rc == 0 )) || return 2
  [[ -n "$renames" ]] || return 1

  local reversed current="$old_path" found=0 hops=0
  local src dst next
  reversed="$(printf '%s\n' "$renames" \
    | awk '{ lines[NR]=$0 } END { for (i=NR; i>=1; i--) print lines[i] }')"
  while (( hops < 100 )); do
    next=""
    while IFS=$'\t' read -r src dst; do
      [[ "$src" == "$current" ]] && next="$dst"
    done <<<"$reversed"
    [[ -n "$next" ]] || break
    current="$next"
    found=1
    hops=$((hops + 1))
  done
  (( found == 1 )) || return 1

  local tree_entry meta mode type
  set +e
  tree_entry="$(git ls-tree "$history_ref" -- "$current" 2>/dev/null)"
  rc=$?
  set -e
  (( rc == 0 )) || return 2
  [[ -n "$tree_entry" ]] || return 1
  meta="${tree_entry%%$'\t'*}"
  mode="${meta%% *}"
  type="${meta#* }"
  type="${type%% *}"
  [[ "$mode" != "120000" && "$type" == "blob" ]] || return 2
  printf '%s' "$current"
}
