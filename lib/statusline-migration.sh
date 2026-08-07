#!/usr/bin/env bash
# SessionStart custom-target statusline migration.
# Sourced only after the runtime dependency manifest is attested.

fi_statusline_target_language() {
  case "$1" in
    *.js|*.mjs|*.cjs) printf '%s' node ;;
    *.py) printf '%s' python ;;
    *.sh|*.bash) printf '%s' bash ;;
    *) printf '%s' "" ;;
  esac
}

fi_statusline_v14_broken() {
  local language="$1" target="$2"
  case "$language" in
    node)
      LC_ALL=C awk '
        /^\/\/ === found-issues plugin segment ===/ { in_block = 1; next }
        /^\/\/ === end found-issues plugin segment ===/ { in_block = 0; next }
        in_block && /process\.env\.HOME/ { has_old = 1 }
        in_block && /os\.homedir/ { has_new = 1 }
        in_block && /function __fiSeg/ { has_new = 1 }
        END { exit (has_old && !has_new ? 0 : 1) }
      ' "$target" 2>/dev/null
      ;;
    python)
      LC_ALL=C awk '
        /^# === found-issues plugin segment ===/ { in_block = 1; next }
        /^# === end found-issues plugin segment ===/ { in_block = 0; next }
        in_block && /environ\.get\(.HOME./ { has_old = 1 }
        in_block && /pathlib/ { has_new = 1 }
        END { exit (has_old && !has_new ? 0 : 1) }
      ' "$target" 2>/dev/null
      ;;
    *) return 1 ;;
  esac
}

fi_statusline_v15_broken() {
  local language="$1" target="$2" start end
  case "$language" in
    node)
      start='^\/\/ === found-issues plugin segment ==='
      end='^\/\/ === end found-issues plugin segment ==='
      ;;
    python|bash)
      start='^# === found-issues plugin segment ==='
      end='^# === end found-issues plugin segment ==='
      ;;
    *) return 1 ;;
  esac
  LC_ALL=C awk -v s="$start" -v e="$end" '
    $0 ~ s { in_block = 1; next }
    $0 ~ e { in_block = 0; next }
    in_block && /--format=segment/ { has_seg = 1 }
    in_block && /--cwd/ { has_cwd = 1 }
    END { exit (has_seg && !has_cwd ? 0 : 1) }
  ' "$target" 2>/dev/null
}

fi_session_migrate_custom_statusline() {
  local harness="$1" fi_bin="$2"
  local settings command target language
  [[ "$harness" == "claude" \
    && "${FOUND_ISSUES_AUTO_MIGRATE:-on}" != "off" ]] || return 0
  settings="$HOME/.claude/settings.json"
  [[ -f "$settings" ]] && command -v jq >/dev/null 2>&1 || return 0
  command="$(jq -r '.statusLine.command // ""' "$settings" 2>/dev/null || true)"
  [[ -n "$command" ]] || return 0
  target="$(printf '%s' "$command" | LC_ALL=C awk '{ print $NF }' \
    | sed "s|\${HOME}|$HOME|g; s|^~|$HOME|")"
  language="$(fi_statusline_target_language "$target")"
  [[ -n "$language" && -f "$target" \
    && "$target" != "$HOME/.claude/statusline.sh" ]] || return 0
  if [[ -L "$target" ]]; then
    printf 'found-issues: skipping statusline shim migration — %s is a symlink; rerun install-statusline manually after dotfile sync.\n' "$target"
    return 0
  fi
  if fi_statusline_v14_broken "$language" "$target" \
      || fi_statusline_v15_broken "$language" "$target"; then
    if "$fi_bin" install-statusline --target "$target" --apply \
        >/dev/null 2>&1; then
      printf 'found-issues: auto-migrated broken statusline shim (v1.4.x POSIX-only or v1.5.x --cwd-less) in %s (timestamped backup written; opt-out: FOUND_ISSUES_AUTO_MIGRATE=off)\n' "$target"
    else
      printf 'found-issues: statusline shim migration FAILED for %s — run `found-issues install-statusline --target %s --apply` manually.\n' "$target" "$target"
    fi
  fi
}
