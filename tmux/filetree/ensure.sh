#!/usr/bin/env bash
# Open the file tree for a pane's window if that window does not already have one.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PANE_ID=${1-}
[[ -n $PANE_ID ]] || exit 0

pane_exists() {
  tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$1"
}

pane_exists "$PANE_ID" || exit 0

if [[ $(tmux show-options -pqv -t "$PANE_ID" @filetree 2>/dev/null) == 1 ]]; then
  "$DIR/ensure-hotkeys.sh" "$PANE_ID"
  exit 0
fi

if [[ $(tmux show-options -pqv -t "$PANE_ID" @filetree-hotkeys 2>/dev/null) == 1 ]]; then
  "$DIR/ensure-hotkeys.sh" "$PANE_ID"
  exit 0
fi

side=$(tmux show-options -pqv -t "$PANE_ID" @filetree-side 2>/dev/null || true)
if [[ -n $side ]] && pane_exists "$side"; then
  "$DIR/ensure-hotkeys.sh" "$side"
  exit 0
fi

if tmux list-panes -t "$PANE_ID" -F '#{@filetree}' 2>/dev/null | grep -qx 1; then
  "$DIR/ensure-hotkeys.sh" "$PANE_ID"
  exit 0
fi

zoomed=$(tmux display-message -p -t "$PANE_ID" '#{window_zoomed_flag}' 2>/dev/null || echo 0)
[[ $zoomed == 1 ]] && exit 0

# "open" must not collapse a tree the other starter just created.
"$DIR/toggle.sh" "$PANE_ID" open
