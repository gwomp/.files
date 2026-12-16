#!/usr/bin/env bash
# Keep a keys pane under the file tree. No-op if the tree is missing.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PANE_ID=${1-}
[[ -n $PANE_ID ]] || exit 0

win=$(tmux display-message -p -t "$PANE_ID" '#{window_id}' 2>/dev/null) || exit 0

tree=
keys=
while IFS='|' read -r id tree_f keys_f; do
  [[ $id == %* ]] || continue
  [[ $tree_f == 1 ]] && tree=$id
  [[ $keys_f == 1 ]] && keys=$id
done < <(tmux list-panes -t "$win" -F '#{pane_id}|#{@filetree}|#{@filetree-hotkeys}' 2>/dev/null)

if [[ -z $tree ]]; then
  if [[ -n $keys ]]; then
    tmux kill-pane -t "$keys" 2>/dev/null || true
  fi
  exit 0
fi

if [[ $(tmux show-options -pqv -t "$tree" @filetree-collapsed 2>/dev/null) == 1 ]]; then
  if [[ -n $keys ]]; then
    tmux kill-pane -t "$keys" 2>/dev/null || true
  fi
  exit 0
fi

if [[ -n $keys ]]; then
  exit 0
fi

# Same race as the tree: two ensures can both observe "no keys pane" and
# each split one. Hold the lock until @filetree-hotkeys is set.
server=$(tmux display-message -p -t "$win" '#{pid}' 2>/dev/null || echo 0)
klock="${TMPDIR:-/tmp}/tmux-filetree-keys-${UID}-${server}-${win#@}"
acquired=0
for _ in {1..50}; do
  if mkdir -- "$klock" 2>/dev/null; then
    echo $$ >"$klock/pid"
    acquired=1
    break
  fi
  holder=$(cat "$klock/pid" 2>/dev/null || true)
  if [[ -z $holder ]] || ! kill -0 "$holder" 2>/dev/null; then
    rm -rf -- "$klock"
    continue
  fi
  sleep 0.05
done
(( acquired == 1 )) || exit 0
trap 'rm -rf -- "$klock"' EXIT

keys=
while IFS='|' read -r id _tree_f keys_f; do
  [[ $id == %* ]] || continue
  [[ $keys_f == 1 ]] && keys=$id
done < <(tmux list-panes -t "$win" -F '#{pane_id}|#{@filetree}|#{@filetree-hotkeys}' 2>/dev/null)
if [[ -n $keys ]]; then
  exit 0
fi

th=$(tmux display-message -p -t "$tree" '#{pane_height}' 2>/dev/null || echo 0)
[[ $th =~ ^[0-9]+$ ]] || exit 0
(( th >= 12 )) || exit 0

h=8
(( th - h < 6 )) && h=4

main=$(tmux show-options -pqv -t "$tree" @filetree-main 2>/dev/null || true)

new=$(tmux split-window -v -l "$h" -d -t "$tree" -P -F '#{pane_id}' \
  "TMUX_FILETREE_MAIN=$(printf '%q' "$main") exec $(printf '%q' "$DIR/../ide/hotkey-pane.sh")" \
  2>/dev/null) || exit 0

tmux set-option -p -t "$new" @filetree-hotkeys 1
tmux set-option -p -t "$new" allow-rename off 2>/dev/null || true
if [[ -n $main ]]; then
  tmux set-option -p -t "$new" @filetree-main "$main"
fi
exit 0
