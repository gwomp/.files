#!/usr/bin/env bash
# Per-window list of files opened from the tree (@filetree-tabs).
# The sidebar Active section reads this; vim's tabline is the editor UI.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RS=$'\x1e'
MODE=${1-}
ARG=${2-}
WIN=${TMUX_WINDOW-}

target() {
  if [[ -n $WIN ]]; then
    printf '%s' "$WIN"
  elif [[ -n ${TMUX_PANE-} ]]; then
    printf '%s' "$TMUX_PANE"
  fi
}

optw() {
  local t
  t=$(target)
  tmux show-options -wv ${t:+-t "$t"} "$1" 2>/dev/null || true
}
setw() {
  local t
  t=$(target)
  tmux set-option -w ${t:+-t "$t"} "$1" "$2" 2>/dev/null || true
}
unsetw() {
  local t
  t=$(target)
  tmux set-option -wu ${t:+-t "$t"} "$1" 2>/dev/null || true
}

load_tabs() {
  local raw p
  raw=$(optw @filetree-tabs)
  TABS=()
  [[ -n $raw ]] || return 0
  raw=${raw//\\036/$'\x1e'}
  while IFS= read -r -d "$RS" p || [[ -n ${p-} ]]; do
    [[ -n $p ]] && TABS+=("$p")
  done < <(printf '%s' "$raw")
}

save_tabs() {
  local out="" t
  for t in "${TABS[@]+"${TABS[@]}"}"; do
    [[ -n $t ]] || continue
    if [[ -n $out ]]; then
      out+="$RS$t"
    else
      out=$t
    fi
  done
  if [[ -n $out ]]; then
    setw @filetree-tabs "$out"
  else
    unsetw @filetree-tabs
  fi
}

abspath() {
  local p=$1
  if command -v realpath >/dev/null 2>&1; then
    realpath -s -- "$p" 2>/dev/null || printf '%s' "$p"
  else
    readlink -f -- "$p" 2>/dev/null || printf '%s' "$p"
  fi
}

find_main() {
  local id
  id=$(tmux list-panes -F '#{pane_id} #{@filetree} #{@filetree-main}' 2>/dev/null \
    | awk '$2 == 1 && $3 ~ /%/ { print $3; exit }') || true
  if [[ -n $id ]]; then
    printf '%s\n' "$id"
    return 0
  fi
  id=$(tmux list-panes -F '#{pane_id} #{@filetree} #{@filetree-hotkeys}' 2>/dev/null \
    | awk '$2 != 1 && $3 != 1 { print $1; exit }') || true
  [[ -n $id ]] && printf '%s\n' "$id"
}

# Drop leftover status-bar chips from older configs. The tree paints Active.
refresh() {
  unsetw @filetree-tabs-line
}

do_format() {
  unsetw @filetree-tabs-line
}

do_sync() {
  local current= f
  declare -A seen=()
  TABS=()
  while [[ $# -gt 0 ]]; do
    case $1 in
      --current)
        shift
        if [[ -n ${1-} ]]; then
          current=$(abspath "$1")
          shift
        fi
        ;;
      *)
        f=$(abspath "$1")
        shift
        [[ -n $f ]] || continue
        [[ -n ${seen[$f]+x} ]] && continue
        seen[$f]=1
        TABS+=("$f")
        ;;
    esac
  done
  save_tabs
  if [[ -n $current ]]; then
    setw @filetree-tab "$current"
  elif (( ${#TABS[@]} > 0 )); then
    setw @filetree-tab "${TABS[0]}"
  else
    unsetw @filetree-tab
  fi
  refresh
}

do_add() {
  local file=$1 i
  [[ -n $file ]] || exit 0
  file=$(abspath "$file")
  load_tabs
  for i in "${!TABS[@]}"; do
    if [[ ${TABS[$i]} == "$file" ]]; then
      setw @filetree-tab "$file"
      refresh
      return 0
    fi
  done
  TABS+=("$file")
  save_tabs
  setw @filetree-tab "$file"
  refresh
}

do_open() {
  local file=$1 main
  [[ -n $file ]] || return 0
  setw @filetree-tab "$file"
  main=$(find_main) || true
  [[ -n $main ]] || { refresh; return 0; }
  TMUX_FILETREE_MAIN=$main "$DIR/open.sh" "$file" || true
}

do_close() {
  local idx=$1 path active next=
  [[ $idx =~ ^[0-9]+$ ]] || exit 0
  load_tabs
  (( idx < ${#TABS[@]} )) || exit 0
  path=${TABS[$idx]}
  active=$(optw @filetree-tab)
  TABS=("${TABS[@]:0:idx}" "${TABS[@]:idx+1}")
  save_tabs
  if [[ $path == "$active" ]]; then
    if (( ${#TABS[@]} > 0 )); then
      if (( idx < ${#TABS[@]} )); then
        next=${TABS[$idx]}
      else
        next=${TABS[-1]}
      fi
      setw @filetree-tab "$next"
      do_open "$next"
      return
    fi
    unsetw @filetree-tab
  fi
  refresh
}

do_click() {
  local r=$1 idx
  [[ -n $r ]] || return 0
  load_tabs
  case $r in
    f[0-9]*)
      idx=${r#f}
      [[ $idx =~ ^[0-9]+$ ]] || return 0
      (( idx < ${#TABS[@]} )) || return 0
      do_open "${TABS[$idx]}"
      ;;
    x[0-9]*)
      idx=${r#x}
      do_close "$idx"
      ;;
  esac
  return 0
}

do_reveal() {
  local file=$1 tree
  [[ -n $file ]] || exit 0
  file=$(abspath "$file")
  setw @filetree-tab "$file"
  tree=$(tmux list-panes -F '#{pane_id} #{@filetree}' 2>/dev/null | awk '$2 == 1 { print $1; exit }')
  [[ -n $tree ]] && tmux send-keys -t "$tree" r
}

case $MODE in
  format) do_format ;;
  add) do_add "$ARG" ;;
  sync) shift; do_sync "$@" ;;
  click) do_click "$ARG" || true ;;
  reveal) do_reveal "$ARG" ;;
  *) exit 1 ;;
esac
exit 0
