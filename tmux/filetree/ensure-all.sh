#!/usr/bin/env bash
# Open the file tree on every window in the current session that does not have one.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Drop leftover header-bar spacers, then old 1-line chrome panes.
tmux list-panes -a -F '#{pane_id} #{@filetree-tabstrip}' 2>/dev/null \
  | awk '$2 == 1 { print $1 }' \
  | while IFS= read -r pane; do
      [[ -n $pane ]] || continue
      tmux kill-pane -t "$pane" 2>/dev/null || true
    done
tmux list-panes -a -F '#{pane_id} #{@filetree-chrome}' 2>/dev/null \
  | awk '$2 == 1 { print $1 }' \
  | while IFS= read -r pane; do
      [[ -n $pane ]] || continue
      tmux kill-pane -t "$pane" 2>/dev/null || true
    done

origin=$(tmux display-message -p '#{pane_id}' 2>/dev/null || true)
origin_win=$(tmux display-message -p '#{window_id}' 2>/dev/null || true)

tmux list-windows -F '#{pane_id}' 2>/dev/null | while IFS= read -r pane; do
  [[ -n $pane ]] || continue
  "$DIR/ensure.sh" "$pane"
done

if [[ -n $origin_win ]]; then
  tmux select-window -t "$origin_win" 2>/dev/null || true
fi
if [[ -n $origin ]]; then
  tmux select-pane -t "$origin" 2>/dev/null || true
fi
