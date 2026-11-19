#!/usr/bin/env bash
# Claude Code status line script
# Mirrors a Starship-style prompt with Claude Code context info
#
# Claude Code reruns this every refreshInterval seconds in every open session,
# and a new run cancels one that hasn't finished, so a run slower than the
# interval never draws anything. Every program start pays an endpoint-security
# scan on this machine, so the script starts exactly one (jq) and does the rest
# with bash builtins: no git, no $(printf) subshells.

input=$(cat)

# Every field in one jq call. Fields are joined with \x1f rather than tabs:
# `read` merges runs of whitespace IFS characters, so an empty field would
# shift every later value one slot left. rate_limits (Pro/Max/Team accounts
# only) and context_window are absent until the session's first API response,
# and each window can be absent independently, so empty fields are normal.
# sw_sid is also consumed by the statusline-watcher block at the bottom.
IFS=$'\x1f' read -r cwd model used_pct five_h seven_d five_h_reset seven_d_reset sw_sid < <(
  printf '%s' "$input" | jq -r '[
    (.workspace.current_dir // .cwd // ""),
    (.model.display_name // ""),
    (.context_window.used_percentage // ""),
    (.rate_limits.five_hour.used_percentage // ""),
    (.rate_limits.seven_day.used_percentage // ""),
    (.rate_limits.five_hour.resets_at // ""),
    (.rate_limits.seven_day.resets_at // ""),
    (.session_id // "")
  ] | map(tostring) | join("\u001f")' 2>/dev/null
)

# Shorten the path: replace $HOME with ~
home_dir="$HOME"
short_cwd="${cwd/#$home_dir/~}"

# Git branch read straight from HEAD. Walk up from cwd to the nearest .git: a
# directory in a normal checkout, a file holding "gitdir: <path>" in a linked
# worktree (whose own git dir has its own HEAD). A detached HEAD shows the
# first 7 characters of the commit; `git rev-parse --short` can print more in
# large repos, where 7 may not be unique.
git_branch=""
git_dir=""
dir=$cwd
while [ -n "$dir" ]; do
  if [ -d "$dir/.git" ]; then
    git_dir="$dir/.git"
    break
  elif [ -f "$dir/.git" ]; then
    gitfile_line=""
    read -r gitfile_line < "$dir/.git"
    git_dir=${gitfile_line#gitdir: }
    [ "${git_dir#/}" = "$git_dir" ] && git_dir="$dir/$git_dir"
    break
  fi
  parent=${dir%/*}
  [ "$parent" = "$dir" ] && break   # relative path with no slash left
  dir=$parent
done
if [ -n "$git_dir" ] && [ -f "$git_dir/HEAD" ]; then
  head_line=""
  read -r head_line < "$git_dir/HEAD"
  case $head_line in
    'ref: refs/heads/'*) git_branch=${head_line#ref: refs/heads/} ;;
    'ref: '*) git_branch=${head_line#ref: } ;;
    *) git_branch=${head_line:0:7} ;;
  esac
fi

# Build the status line with ANSI colors (printf handles escape sequences)
dir_part="$short_cwd"

line=""

# The bar carries three number-bearing clusters that mean different things —
# where you are, what this session is doing, what the account has left. Run
# together they read as one undifferentiated string of percentages, so groups
# are joined by a dim │ (the same divider the watcher block below uses).
# add_group emits the separator only between two non-empty groups, which keeps
# the bar from opening or ending with a dangling divider when a field is absent.
printf -v sep ' \033[90m│\033[0m '

add_group() {
  [ -z "$1" ] && return
  [ -n "$line" ] && line+="$sep"
  line+="$1"
}

# location: directory in bold blue, git branch in yellow
printf -v loc '\033[1;34m%s\033[0m' "$dir_part"
if [ -n "$git_branch" ]; then
  printf -v frag ' \033[33m(%s)\033[0m' "$git_branch"
  loc+=$frag
fi
add_group "$loc"

# session: model in magenta, context window green until it gets tight
ses=""
if [ -n "$model" ]; then
  printf -v ses '\033[35m[%s]\033[0m' "$model"
fi
if [ -n "$used_pct" ]; then
  used_int=${used_pct%.*}
  if [ "$used_int" -ge 80 ] 2>/dev/null; then
    printf -v frag ' \033[31mctx:%s%%\033[0m' "$used_int"
  else
    printf -v frag ' \033[32mctx:%s%%\033[0m' "$used_int"
  fi
  ses+=$frag
fi
add_group "${ses# }"

# Rate-limit window: "5h:9%" green under 50, yellow to 79, red at 80+. The
# reset clock is appended only once a window runs hot — when there's headroom
# the timestamp is noise, and when there isn't it's the only number that helps.
# (Replaces an older block that rendered wall-clock session duration as "/5h";
# elapsed time is not utilization, so it read as data while telling you nothing.)
# Sets $seg rather than printing, so callers need no $(...) subshell. The
# `date` call is the only extra program start, and only for a window at 80%+.
limit_seg() {
  local label=$1 pct=$2 reset=$3 color
  seg=""
  [ -z "$pct" ] && return
  local int=${pct%.*}
  if [ "$int" -ge 80 ] 2>/dev/null; then
    color=31
  elif [ "$int" -ge 50 ] 2>/dev/null; then
    color=33
  else
    color=32
  fi
  local text="$label:$int%"
  if [ "$int" -ge 80 ] 2>/dev/null && [ -n "$reset" ]; then
    local at
    at=$(date -r "$reset" +%H:%M 2>/dev/null) && text+="→$at"
  fi
  printf -v seg '\033[%sm%s\033[0m' "$color" "$text"
}

# The two windows are divided by a · rather than the group │, so the split
# between them stays subordinate to the split between groups — one glyph per
# level of nesting. Same empty-safe join as add_group: with only one window
# present (each can be absent independently) no divider is emitted at all.
printf -v subsep ' \033[90m·\033[0m '

add_quota() {
  [ -z "$1" ] && return
  [ -n "$quota" ] && quota+="$subsep"
  quota+="$1"
}

quota=""
limit_seg 5h "$five_h" "$five_h_reset"
add_quota "$seg"
limit_seg 7d "$seven_d" "$seven_d_reset"
add_quota "$seg"
add_group "$quota"

printf '%s' "$line"



# >>> statusline-watcher >>>
# Progress watchers from ~/.claude/statusline-watcher/state-<session>.json,
# rendered as extra status-bar rows. Managed by the statusline-watcher skill —
# install.sh replaces everything between these markers on update; edit the
# skill repo, not this copy.
# Requires: bash 3.2+, jq, and the host script capturing stdin as $input
# (input=$(cat)). A host that already parsed the session id can set $sw_sid
# before this block to save a jq start.
#
# Claude Code cancels a status-line run that is still going when the next
# refresh starts, so this block keeps program starts to a minimum: none while
# no watcher is active, and one jq (which also supplies the clock) when one is.
if [ -z "${sw_sid+set}" ]; then
  sw_sid=$(printf '%s' "${input:-}" | jq -r '.session_id // empty' 2>/dev/null)
fi
if [ -n "$sw_sid" ]; then
  sw_state="$HOME/.claude/statusline-watcher/state-${sw_sid}.json"
  sw_ttl=3600
  if [ -s "$sw_state" ]; then
    sw_spin='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
    sw_cols=${COLUMNS:-120}
    sw_line=""
    sw_line_len=0
    # First output line: now, layout, widest label, widest count. Then one
    # line per live watcher.
    {
      if IFS=$'\t' read -r sw_now sw_layout sw_maxlabel sw_maxcount && [ -n "$sw_now" ]; then
        sw_frame="${sw_spin:$((sw_now % 10)):1}"
        while IFS=$'\t' read -r sw_label sw_cur sw_tot sw_started sw_eta; do
          sw_span=$((sw_eta - sw_started)); [ "$sw_span" -le 0 ] && sw_span=1
          sw_pct=$(( (sw_now - sw_started) * 100 / sw_span ))
          [ "$sw_pct" -gt 100 ] && sw_pct=100
          [ "$sw_pct" -lt 0 ] && sw_pct=0
          sw_filled=$((sw_pct * 12 / 100))
          sw_bar=""
          for ((sw_i = 0; sw_i < 12; sw_i++)); do
            if [ "$sw_i" -lt "$sw_filled" ]; then sw_bar+="█"; else sw_bar+="░"; fi
          done
          sw_left=$((sw_eta - sw_now))
          if [ "$sw_left" -ge 0 ]; then
            sw_time_plain="${sw_left}s left"
            printf -v sw_time '\033[36m%s\033[0m' "$sw_time_plain"
          else
            sw_time_plain="overdue $((-sw_left))s"
            printf -v sw_time '\033[31m%s\033[0m' "$sw_time_plain"
          fi
          sw_count="$sw_cur/$sw_tot"
          if [ "$sw_layout" = "stack" ]; then
            printf -v sw_label '%-*s' "$sw_maxlabel" "$sw_label"
            printf -v sw_count '%-*s' "$sw_maxcount" "$sw_count"
          fi
          printf -v sw_seg '%s \033[1m%s\033[0m \033[33m%s\033[0m [%s] %s' \
            "$sw_frame" "$sw_label" "$sw_count" "$sw_bar" "$sw_time"
          sw_plain="$sw_frame $sw_label $sw_count [$sw_bar] $sw_time_plain"
          sw_seg_len=${#sw_plain}
          if [ "$sw_layout" = "stack" ]; then
            printf '\n%s' "$sw_seg"
          elif [ -z "$sw_line" ]; then
            sw_line="$sw_seg"
            sw_line_len=$sw_seg_len
          elif [ $((sw_line_len + 3 + sw_seg_len)) -le "$sw_cols" ]; then
            sw_line+=" │ $sw_seg"
            sw_line_len=$((sw_line_len + 3 + sw_seg_len))
          else
            printf '\n%s' "$sw_line"
            sw_line="$sw_seg"
            sw_line_len=$sw_seg_len
          fi
        done
      fi
    } < <(jq -r --argjson ttl "$sw_ttl" '
      (now | floor) as $now
      | [.watchers[]? | select(($now - .started_at) < $ttl)] as $live
      | ([$now, (.layout // "row"),
          ([$live[] | .label | length] | max // 0),
          ([$live[] | "\(.current)/\(.total)" | length] | max // 0)] | @tsv),
        ($live[] | [.label, .current, .total, .started_at, .eta_at] | @tsv)' \
      "$sw_state" 2>/dev/null)
    if [ -n "$sw_line" ]; then printf '\n%s' "$sw_line"; fi
  fi
fi
# <<< statusline-watcher <<<
