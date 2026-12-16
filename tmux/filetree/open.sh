#!/usr/bin/env bash
# Open a file in a dedicated editor pane. Never type into the shell.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
file=${1-}
main=${TMUX_FILETREE_MAIN-}
[[ -n $file && -n $main ]] || exit 1

EDITOR_CMD=${EDITOR:-vim}
EDITOR_PCT=70
MIN_SPLIT_H=8

if command -v realpath >/dev/null 2>&1; then
  file=$(realpath -s -- "$file")
else
  file=$(readlink -f -- "$file")
fi

[[ -e $file ]] || exit 1

pane_exists() {
  tmux list-panes -a -F '#{pane_id}' 2>/dev/null | grep -qx -- "$1"
}

pane_cmd() {
  tmux display-message -p -t "$1" '#{pane_current_command}' 2>/dev/null || true
}

is_vim() {
  case $1 in
    vim|vi|nvim|view|vimdiff) return 0 ;;
    *) return 1 ;;
  esac
}

set_editor_title() {
  local pane=$1
  local name
  name=$(basename -- "$file")
  tmux set-option -p -t "$pane" @filetree-edit-name "$name" 2>/dev/null || true
  tmux select-pane -t "$pane" -T "$name" 2>/dev/null || true
}

remember_editor() {
  local ed=$1
  local side

  tmux set-option -p -t "$main" @filetree-editor "$ed" 2>/dev/null || true
  tmux set-option -p -t "$ed" @filetree-is-editor 1 2>/dev/null || true
  set_editor_title "$ed"
  if [[ -n ${TMUX_PANE-} ]]; then
    tmux set-option -p -t "$TMUX_PANE" @filetree-editor "$ed" 2>/dev/null || true
  fi
  side=$(tmux show-options -pqv -t "$main" @filetree-side 2>/dev/null || true)
  if [[ -n $side ]] && pane_exists "$side"; then
    tmux set-option -p -t "$side" @filetree-editor "$ed" 2>/dev/null || true
    tmux set-option -p -t "$ed" @filetree-side "$side" 2>/dev/null || true
  fi
}

forget_editor() {
  local ed=$1
  tmux set-option -pu -t "$ed" @filetree-is-editor 2>/dev/null || true
  if [[ $(tmux show-options -pqv -t "$main" @filetree-editor 2>/dev/null) == "$ed" ]]; then
    tmux set-option -pu -t "$main" @filetree-editor 2>/dev/null || true
  fi
  if [[ -n ${TMUX_PANE-} && $(tmux show-options -pqv -t "$TMUX_PANE" @filetree-editor 2>/dev/null) == "$ed" ]]; then
    tmux set-option -pu -t "$TMUX_PANE" @filetree-editor 2>/dev/null || true
  fi
}

find_editor() {
  local ed win cand
  for cand in \
    "$(tmux show-options -pqv -t "$main" @filetree-editor 2>/dev/null || true)" \
    "$( [[ -n ${TMUX_PANE-} ]] && tmux show-options -pqv -t "$TMUX_PANE" @filetree-editor 2>/dev/null || true )"
  do
    if [[ -n $cand ]] && pane_exists "$cand"; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  win=$(tmux display-message -p -t "$main" '#{window_id}' 2>/dev/null) || return 1
  ed=$(tmux list-panes -t "$win" -F '#{pane_id} #{@filetree-is-editor}' 2>/dev/null \
    | awk '$2 == 1 { print $1; exit }') || true
  if [[ -n $ed ]] && pane_exists "$ed"; then
    printf '%s\n' "$ed"
    return 0
  fi
  return 1
}

vim_edit() {
  local pane=$1
  local vimpath=$file
  vimpath=${vimpath//\'/\'\'}
  tmux send-keys -t "$pane" Escape
  # Reuse an existing tab for this file, otherwise open a new one.
  tmux send-keys -t "$pane" -l ":execute 'tab drop' fnameescape('${vimpath}')"
  tmux send-keys -t "$pane" Enter
  tmux select-pane -t "$pane"
}

open_new_window() {
  tmux new-window -a -c "$(dirname -- "$file")" -- "$EDITOR_CMD" "$file"
  "$DIR/tabs.sh" add "$file" || true
}

spawn_editor() {
  local ed h zoomed

  pane_exists "$main" || exit 1

  zoomed=$(tmux display-message -p -t "$main" '#{window_zoomed_flag}' 2>/dev/null || echo 0)
  if [[ $zoomed == 1 ]]; then
    tmux resize-pane -Z -t "$main" 2>/dev/null || true
  fi

  h=$(tmux display-message -p -t "$main" '#{pane_height}' 2>/dev/null || echo 0)
  if ! [[ $h =~ ^[0-9]+$ ]] || (( h < MIN_SPLIT_H )); then
    open_new_window
    return
  fi

  ed=$(tmux split-window -v -b -l "${EDITOR_PCT}%" -t "$main" \
    -c "$(dirname -- "$file")" -P -F '#{pane_id}' \
    -- "$EDITOR_CMD" "$file" 2>/dev/null) || ed=
  if [[ -z $ed ]] || ! pane_exists "$ed"; then
    open_new_window
    return
  fi
  remember_editor "$ed"
  "$DIR/tabs.sh" add "$file" || true
  tmux select-pane -t "$ed"
}

pane_exists "$main" || exit 1

editor=$(find_editor || true)
if [[ -n $editor ]]; then
  if is_vim "$(pane_cmd "$editor")"; then
    remember_editor "$editor"
    vim_edit "$editor"
    "$DIR/tabs.sh" add "$file" || true
    exit 0
  fi
  forget_editor "$editor"
fi

if is_vim "$(pane_cmd "$main")"; then
  remember_editor "$main"
  vim_edit "$main"
  "$DIR/tabs.sh" add "$file" || true
  exit 0
fi

spawn_editor
