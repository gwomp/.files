#!/usr/bin/env bash
# Toggle the left file-tree between expanded and a visible collapsed rail.
# The tree pane is never killed by this script.
# Usage: toggle.sh <pane_id> [focus|open]
#   focus  expand if needed and select the tree
#   open   ensure the tree is expanded; never collapse it
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PANE_ID=${1-}
ACTION=${2-}
FOCUS=
[[ $ACTION == focus ]] && FOCUS=focus
WIDTH_DEFAULT=56
WIDTH_MIN=40
WIDTH_COLLAPSED=3
MIN_MAIN=24
WIDTHS_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/tmux/filetree/widths.txt"

[[ -n $PANE_ID ]] || exit 1
mkdir -p "$(dirname "$WIDTHS_FILE")"
touch "$WIDTHS_FILE"

pane_exists() {
  tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1"
}

get_width() {
  tmux display-message -p -t "$1" '#{pane_width}'
}

get_path() {
  tmux display-message -p -t "$1" '#{pane_current_path}'
}

saved_width_for() {
  awk -F '\t' -v p="$1" '$1 == p { print $2; exit }' "$WIDTHS_FILE"
}

save_width_for() {
  local path=$1 width=$2 tmp
  tmp=$(mktemp)
  if awk -F '\t' -v p="$path" '$1 == p { found=1 } END { exit !found }' "$WIDTHS_FILE"; then
    awk -F '\t' -v p="$path" -v w="$width" 'BEGIN { OFS="\t" } $1 == p { $2 = w } { print }' "$WIDTHS_FILE" >"$tmp"
  else
    cat "$WIDTHS_FILE" >"$tmp"
    printf '%s\t%s\n' "$path" "$width" >>"$tmp"
  fi
  mv "$tmp" "$WIDTHS_FILE"
}

kill_keys_for() {
  local side=$1 win kid
  win=$(tmux display-message -p -t "$side" '#{window_id}' 2>/dev/null || true)
  [[ -n $win ]] || return 0
  while IFS= read -r kid; do
    [[ -n $kid ]] || continue
    tmux kill-pane -t "$kid" 2>/dev/null || true
  done < <(tmux list-panes -t "$win" -F '#{pane_id} #{@filetree-hotkeys}' 2>/dev/null | awk '$2 == 1 { print $1 }')
}

is_collapsed() {
  [[ $(tmux show-options -pqv -t "$1" @filetree-collapsed 2>/dev/null) == 1 ]]
}

# Hitting the key from inside the tree or keys pane targets that window's main pane.
if [[ $(tmux show-options -pqv -t "$PANE_ID" @filetree 2>/dev/null) == 1 \
   || $(tmux show-options -pqv -t "$PANE_ID" @filetree-hotkeys 2>/dev/null) == 1 ]]; then
  main=$(tmux show-options -pqv -t "$PANE_ID" @filetree-main 2>/dev/null || true)
  if [[ -n $main ]] && pane_exists "$main"; then
    PANE_ID=$main
  fi
fi

SIDE_ID=$(tmux show-options -pqv -t "$PANE_ID" @filetree-side 2>/dev/null || true)
if [[ -z $SIDE_ID ]] || ! pane_exists "$SIDE_ID"; then
  SIDE_ID=$(tmux list-panes -t "$PANE_ID" -F '#{pane_id} #{@filetree}' 2>/dev/null \
    | awk '$2 == 1 { print $1; exit }') || true
fi

collapse_sidebar() {
  local side=$1
  local path width

  is_collapsed "$side" && return 0
  path=$(get_path "$PANE_ID")
  width=$(get_width "$side")
  if [[ $width =~ ^[0-9]+$ ]] && (( width >= WIDTH_MIN )); then
    save_width_for "$path" "$width"
  fi
  kill_keys_for "$side"
  tmux set-option -p -t "$side" @filetree-collapsed 1
  tmux set-option -p -t "$side" @filetree-header '▶' 2>/dev/null || true
  tmux resize-pane -t "$side" -x "$WIDTH_COLLAPSED" 2>/dev/null || true
  if pane_exists "$PANE_ID" && [[ $FOCUS != focus ]]; then
    tmux select-pane -t "$PANE_ID"
  fi
}

expand_sidebar() {
  local side=$1
  local path width pane_w win_w maxw saved

  path=$(get_path "$PANE_ID")
  win_w=$(tmux display-message -p -t "$PANE_ID" '#{window_width}')
  width=$WIDTH_DEFAULT
  saved=$(saved_width_for "$path")
  if [[ $saved =~ ^[0-9]+$ ]] && (( saved >= WIDTH_MIN )); then
    width=$saved
  fi
  maxw=$((win_w * 2 / 5))
  (( maxw < WIDTH_MIN )) && maxw=$WIDTH_MIN
  (( width > maxw )) && width=$maxw
  pane_w=$(get_width "$PANE_ID")
  if (( pane_w + $(get_width "$side") - width < MIN_MAIN )); then
    tmux display-message 'Pane too narrow for file tree'
    return 0
  fi
  tmux set-option -pu -t "$side" @filetree-collapsed 2>/dev/null || true
  tmux resize-pane -t "$side" -x "$width" 2>/dev/null || true
  "$DIR/ensure-hotkeys.sh" "$side"
  if [[ $FOCUS == focus ]]; then
    tmux select-pane -t "$side"
  elif pane_exists "$PANE_ID"; then
    tmux select-pane -t "$PANE_ID"
  fi
}

# Two starters (config load and the new-session hook) can both decide the
# window has no tree. Hold this until @filetree is set so the second one
# attaches to the pane the first one just opened.
acquire_open_lock() {
  local win=$1 server holder i
  server=$(tmux display-message -p -t "$win" '#{pid}' 2>/dev/null || echo 0)
  OPEN_LOCK="${TMPDIR:-/tmp}/tmux-filetree-open-${UID}-${server}-${win#@}"
  for i in {1..50}; do
    if mkdir -- "$OPEN_LOCK" 2>/dev/null; then
      echo $$ >"$OPEN_LOCK/pid"
      return 0
    fi
    holder=$(cat "$OPEN_LOCK/pid" 2>/dev/null || true)
    if [[ -z $holder ]] || ! kill -0 "$holder" 2>/dev/null; then
      rm -rf -- "$OPEN_LOCK"
      continue
    fi
    sleep 0.05
  done
  return 1
}

release_open_lock() {
  [[ -n ${OPEN_LOCK-} ]] || return 0
  rm -rf -- "$OPEN_LOCK"
  OPEN_LOCK=
  trap - EXIT
}

open_sidebar() {
  local path width pane_w win_w maxw saved side existing win

  path=$(get_path "$PANE_ID")
  pane_w=$(get_width "$PANE_ID")
  win_w=$(tmux display-message -p -t "$PANE_ID" '#{window_width}')
  width=$WIDTH_DEFAULT
  saved=$(saved_width_for "$path")
  if [[ $saved =~ ^[0-9]+$ ]] && (( saved >= WIDTH_MIN )); then
    width=$saved
  fi

  maxw=$((win_w * 2 / 5))
  (( maxw < WIDTH_MIN )) && maxw=$WIDTH_MIN
  (( width > maxw )) && width=$maxw
  if (( pane_w - width < MIN_MAIN )); then
    tmux display-message 'Pane too narrow for file tree'
    exit 0
  fi

  win=$(tmux display-message -p -t "$PANE_ID" '#{window_id}' 2>/dev/null || true)
  [[ -n $win ]] || return 0
  acquire_open_lock "$win" || return 0
  trap release_open_lock EXIT

  existing=$(tmux list-panes -t "$PANE_ID" -F '#{pane_id} #{@filetree}' 2>/dev/null \
    | awk '$2 == 1 { print $1; exit }') || true
  if [[ -n $existing ]]; then
    tmux set-option -p -t "$PANE_ID" @filetree-side "$existing"
    release_open_lock
    "$DIR/ensure-hotkeys.sh" "$existing"
    return 0
  fi

  side=$(tmux split-window -h -b -f -l "$width" -t "$PANE_ID" -c "$path" -P -F '#{pane_id}' \
    "TMUX_FILETREE_MAIN=$(printf '%q' "$PANE_ID") exec $(printf '%q' "$DIR/browse.sh")") || {
    release_open_lock
    return 0
  }

  tmux resize-pane -t "$side" -x "$width" 2>/dev/null || true

  tmux set-option -p -t "$side" @filetree 1
  tmux set-option -p -t "$side" @filetree-main "$PANE_ID"
  tmux set-option -p -t "$PANE_ID" @filetree-side "$side"

  local ed
  ed=$(tmux show-options -pqv -t "$PANE_ID" @filetree-editor 2>/dev/null || true)
  if [[ -n $ed ]] && pane_exists "$ed"; then
    tmux set-option -p -t "$side" @filetree-editor "$ed"
    tmux set-option -p -t "$ed" @filetree-side "$side"
  fi

  release_open_lock

  if [[ $FOCUS != focus ]]; then
    tmux select-pane -t "$PANE_ID"
  fi
  "$DIR/ensure-hotkeys.sh" "$side"
}

if [[ -n $SIDE_ID ]] && pane_exists "$SIDE_ID"; then
  if [[ $ACTION == open ]]; then
    if is_collapsed "$SIDE_ID"; then
      expand_sidebar "$SIDE_ID"
    else
      "$DIR/ensure-hotkeys.sh" "$SIDE_ID"
      if pane_exists "$PANE_ID"; then
        tmux select-pane -t "$PANE_ID"
      fi
    fi
  elif [[ $FOCUS == focus ]]; then
    if is_collapsed "$SIDE_ID"; then
      expand_sidebar "$SIDE_ID"
    else
      tmux select-pane -t "$SIDE_ID"
    fi
  elif is_collapsed "$SIDE_ID"; then
    expand_sidebar "$SIDE_ID"
  else
    collapse_sidebar "$SIDE_ID"
  fi
else
  open_sidebar
fi
