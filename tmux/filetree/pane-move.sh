#!/usr/bin/env bash
# Spatial pane move for tmux's pane menu (right-click / prefix >).
set -uo pipefail

MODE=${1-}
DIRN=${2-}
SRC=${3-}

is_tree() {
  [[ $(tmux show-options -pqv -t "$1" @filetree 2>/dev/null) == 1 ]]
}

is_chrome() {
  is_tree "$1" || [[ $(tmux show-options -pqv -t "$1" @filetree-hotkeys 2>/dev/null) == 1 ]]
}

geom() {
  tmux display-message -p -t "$1" "$2"
}

pin_tree_left() {
  local tree content tleft
  tree=$(tmux list-panes -F '#{pane_id} #{@filetree}' 2>/dev/null | awk '$2 == 1 { print $1; exit }')
  [[ -n $tree ]] || return 0
  tleft=$(geom "$tree" '#{pane_left}') || return 0
  [[ $tleft =~ ^[0-9]+$ ]] || return 0
  (( tleft == 0 )) && return 0
  content=$(tmux list-panes -F '#{pane_id} #{@filetree} #{@filetree-hotkeys}' 2>/dev/null \
    | awk '$2 != 1 && $3 != 1 { print $1; exit }')
  [[ -n $content ]] || return 0
  tmux join-pane -h -b -f -d -s "$tree" -t "$content" 2>/dev/null || true
  local win kid
  win=$(geom "$tree" '#{window_id}') || return 0
  while IFS= read -r kid; do
    [[ -n $kid ]] || continue
    tmux kill-pane -t "$kid" 2>/dev/null || true
  done < <(tmux list-panes -t "$win" -F '#{pane_id} #{@filetree-hotkeys}' 2>/dev/null | awk '$2 == 1 { print $1 }')
  "$(dirname "$0")/ensure-hotkeys.sh" "$tree" 2>/dev/null || true
}

find_neighbor() {
  local src=$1 dir=$2
  local stop sleft sright sbot id top left right bottom
  NB=
  stop=$(geom "$src" '#{pane_top}')
  sleft=$(geom "$src" '#{pane_left}')
  sright=$(geom "$src" '#{pane_right}')
  sbot=$(geom "$src" '#{pane_bottom}')
  while IFS=$'\t' read -r id top left right bottom; do
    [[ $id == "$src" ]] && continue
    is_chrome "$id" && continue
    [[ $top =~ ^[0-9]+$ && $left =~ ^[0-9]+$ && $right =~ ^[0-9]+$ && $bottom =~ ^[0-9]+$ ]] || continue
    case $dir in
      left)
        if (( right == sleft - 1 || right == sleft - 2 )) && (( top <= sbot && bottom >= stop )); then
          NB=$id
          return 0
        fi
        ;;
      right)
        if (( left == sright + 1 || left == sright + 2 )) && (( top <= sbot && bottom >= stop )); then
          NB=$id
          return 0
        fi
        ;;
      up)
        if (( bottom == stop - 1 || bottom == stop - 2 )) && (( left <= sright && right >= sleft )); then
          NB=$id
          return 0
        fi
        ;;
      down)
        if (( top == sbot + 1 || top == sbot + 2 )) && (( left <= sright && right >= sleft )); then
          NB=$id
          return 0
        fi
        ;;
    esac
  done < <(tmux list-panes -F '#{pane_id}	#{pane_top}	#{pane_left}	#{pane_right}	#{pane_bottom}' 2>/dev/null)
  return 1
}

other_content() {
  local src=$1
  local sleft sright stop sbot id top left right bottom
  DST=
  stop=$(geom "$src" '#{pane_top}')
  sleft=$(geom "$src" '#{pane_left}')
  sright=$(geom "$src" '#{pane_right}')
  sbot=$(geom "$src" '#{pane_bottom}')
  while IFS=$'\t' read -r id top left right bottom; do
    [[ $id == "$src" ]] && continue
    is_chrome "$id" && continue
    [[ $top =~ ^[0-9]+$ && $left =~ ^[0-9]+$ ]] || continue
    if (( left <= sright && right >= sleft )) || (( top <= sbot && bottom >= stop )); then
      DST=$id
      return 0
    fi
  done < <(tmux list-panes -F '#{pane_id}	#{pane_top}	#{pane_left}	#{pane_right}	#{pane_bottom}' 2>/dev/null)
  DST=$(tmux list-panes -F '#{pane_id} #{@filetree} #{@filetree-hotkeys}' 2>/dev/null \
    | awk -v s="$src" '$1 != s && $2 != 1 && $3 != 1 { print $1; exit }')
  [[ -n $DST ]]
}

do_move() {
  local dir=$1 src=$2 dest
  [[ -n $src ]] || exit 0
  is_chrome "$src" && exit 0
  case $dir in
    left|right|up|down) ;;
    *) exit 1 ;;
  esac

  if find_neighbor "$src" "$dir"; then
    if tmux swap-pane -d -s "$src" -t "$NB" 2>/dev/null; then
      pin_tree_left
      tmux select-pane -t "$src" 2>/dev/null || true
      exit 0
    fi
  fi

  other_content "$src" || {
    tmux display-message 'No pane in that direction'
    exit 0
  }
  dest=$DST
  case $dir in
    left)  tmux join-pane -h -b -d -s "$src" -t "$dest" ;;
    right) tmux join-pane -h -d -s "$src" -t "$dest" ;;
    up)    tmux join-pane -v -b -d -s "$src" -t "$dest" ;;
    down)  tmux join-pane -v -d -s "$src" -t "$dest" ;;
  esac || {
    tmux display-message 'Could not move pane'
    exit 0
  }
  pin_tree_left
  tmux select-pane -t "$src" 2>/dev/null || true
}

case $MODE in
  swap) do_move "$DIRN" "$SRC" ;;
  *) exit 1 ;;
esac
