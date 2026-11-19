# rex-restore: after a Rex server restart, relaunch each pane's Claude conversation.
# Records are written per pane by ~/.claude/hooks/rex-pane-record.sh.
# Usage: rex-restore      show the plan, then ask before typing anything
#        rex-restore -y   skip the question
rex-restore() {
  emulate -L zsh
  setopt null_glob
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/rex-claude"
  local yes=0; [[ "$1" == "-y" ]] && yes=1
  local -a todo
  local f blk sid cwd name fg rs

  for f in "$dir"/*.json; do
    blk=$(jq -r .block_id "$f"); sid=$(jq -r .session_id "$f")
    cwd=$(jq -r .cwd "$f"); name=$(jq -r '.name // ""' "$f")
    rs=$(jq -r '.rex_session // ""' "$f")
    fg=$(rex block call ${rs:+-s "$rs"} -b "$blk" process 2>/dev/null | jq -r '.foreground.name // empty' 2>/dev/null)
    if [[ -z "$fg" ]]; then
      printf 'gone   %s  %s %s\n' "${blk: -8}" "$sid" "$name"
    elif [[ "$fg" != (zsh|-zsh|bash|sh) ]]; then
      printf 'busy   %s  running %s, skipped\n' "${blk: -8}" "$fg"
    else
      printf 'resume %s  %s %s\n' "${blk: -8}" "$sid" "$name"
      todo+=("$blk"$'\t'"$sid"$'\t'"$cwd"$'\t'"$rs")
    fi
  done

  (( ${#todo} )) || { echo "nothing to resume"; return 0; }
  if (( ! yes )); then
    read -q "?Resume ${#todo} pane(s)? [y/N] " || { echo; return 1; }
    echo
  fi

  local row
  for row in "${todo[@]}"; do
    IFS=$'\t' read -r blk sid cwd rs <<< "$row"
    rex block send ${rs:+-s "$rs"} -b "$blk" "cd ${(q)cwd} && cls --resume $sid"$'\n'
  done
}
