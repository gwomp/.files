#!/usr/bin/env bash
# Close a window when every remaining pane is chrome (file tree / keys).
# If that was the last window, the session ends.
set -uo pipefail

ensure_tree_if_missing() {
  local win=$1
  local real tree

  tree=$(tmux list-panes -t "$win" -F '#{@filetree}' 2>/dev/null | awk '$1 == 1 { n++ } END { print n+0 }') || return 0
  (( tree > 0 )) && return 0
  real=$(tmux list-panes -t "$win" -F '#{pane_id} #{@filetree} #{@filetree-hotkeys}' 2>/dev/null \
    | awk '$2 != 1 && $3 != 1 { print $1; exit }') || true
  [[ -n $real ]] || return 0
  "$DIR/ensure.sh" "$real"
}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

close_if_only_tree() {
  local win=$1
  local real

  real=$(tmux list-panes -t "$win" -F '#{@filetree}	#{@filetree-hotkeys}' 2>/dev/null \
    | awk -F '\t' '$1 != 1 && $2 != 1 { n++ } END { print n+0 }') || return 0
  if [[ $real != 0 ]]; then
    return 0
  fi
  tmux kill-window -t "$win" 2>/dev/null || true
}

tmux list-windows -F '#{window_id}' 2>/dev/null \
  | while IFS= read -r win; do
      [[ -n $win ]] || continue
      close_if_only_tree "$win"
    done

tmux list-windows -F '#{window_id}' 2>/dev/null \
  | while IFS= read -r win; do
      [[ -n $win ]] || continue
      ensure_tree_if_missing "$win"
    done

