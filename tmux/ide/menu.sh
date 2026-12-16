#!/usr/bin/env bash
# Tomorrow Night 80s context menu. Source this, or:
#   menu.sh show -t PANE -x R -y '#{popup_pane_top}' -T 'Title' id 'Label' ...
# Hover highlight, keyboard, click. Choice lands in @ide-menu-choice.
# No python. Used by the sidebar overlay and every tmux popup menu.

# shellcheck source=/home/cungaro/.files/tmux/colors/Tomorrow-Night-Eighties.sh
. "${TMUX_IDE_COLORS:-$HOME/.files/tmux/colors/Tomorrow-Night-Eighties.sh}"

menu_open=0
menu_items=()
menu_ids=()
menu_sel=0
menu_row=1
menu_col=1
menu_w=12
menu_title=
MENU_SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/menu.sh"

menu_trunc() {
  local max=$1
  if (( ${#_s} > max )); then
    if (( max <= 1 )); then
      _s=${_s:0:max}
    else
      _s="${_s:0:$((max - 1))}…"
    fi
  fi
}

close_menu() {
  menu_open=0
  menu_items=()
  menu_ids=()
  menu_sel=0
  printf '\033[?1003l\033[?1000h' 2>/dev/null || true
}

menu_add() {
  menu_ids+=("$1")
  menu_items+=("$2")
}

menu_clear() {
  menu_items=()
  menu_ids=()
  menu_sel=0
  menu_title=${1-}
}

menu_measure() {
  local i len=0
  (( ${#menu_title} > len )) && len=${#menu_title}
  for (( i = 0; i < ${#menu_items[@]}; i++ )); do
    (( ${#menu_items[i]} > len )) && len=${#menu_items[i]}
  done
  menu_w=$((len + 4))
  (( menu_w < 12 )) && menu_w=12
  if [[ ${cols-} =~ ^[0-9]+$ ]]; then
    (( menu_w > cols )) && menu_w=$cols
  fi
  if (( ${#menu_title} > menu_w - 2 && menu_w > 3 )); then
    menu_title="${menu_title:0:$((menu_w - 3))}…"
  fi
}

menu_height() {
  local h=$(( ${#menu_items[@]} + 2 ))
  (( h < 3 )) && h=3
  printf '%s' "$h"
}

place_menu() {
  local x=$1 y=$2
  local h
  h=$(menu_height)
  [[ ${cols-} =~ ^[0-9]+$ ]] || cols=40
  [[ ${rows-} =~ ^[0-9]+$ ]] || rows=24
  (( h > rows )) && h=$rows

  menu_col=$x
  (( menu_col + menu_w - 1 > cols )) && menu_col=$((cols - menu_w + 1))
  (( menu_col < 1 )) && menu_col=1

  menu_row=$y
  (( menu_row + h - 1 > rows )) && menu_row=$((rows - h + 1))
  (( menu_row < 1 )) && menu_row=1
}

menu_show() {
  menu_open=1
  printf '\033[?1003h\033[?1006h' 2>/dev/null || true
}

draw_menu() {
  (( menu_open )) || return
  local i r bar label
  bar=
  for (( i = 0; i < menu_w - 2; i++ )); do
    bar+='─'
  done

  r=$menu_row
  _s=$menu_title
  menu_trunc $((menu_w - 2))
  printf '\033[%s;%sH%s┌%s%-*s%s┐%s' "$r" "$menu_col" "$C_MENU_BORDER" "$C_MENU_TITLE" $((menu_w - 2)) "$_s" "$C_MENU_BORDER" "$C_RESET"

  for (( i = 0; i < ${#menu_items[@]}; i++ )); do
    r=$((menu_row + 1 + i))
    if [[ -z ${menu_ids[i]} && -z ${menu_items[i]} ]]; then
      printf '\033[%s;%sH%s├%s┤%s' "$r" "$menu_col" "$C_MENU_BORDER" "$bar" "$C_RESET"
      continue
    fi
    label=" ${menu_items[i]}"
    _s=$label
    menu_trunc $((menu_w - 2))
    printf '\033[%s;%sH' "$r" "$menu_col"
    if (( i == menu_sel )); then
      printf '%s│%s%-*s%s│%s' "$C_MENU_BORDER" "$C_MENU_SEL" $((menu_w - 2)) "$_s" "$C_MENU_BORDER" "$C_RESET"
    else
      printf '%s│%s%-*s%s│%s' "$C_MENU_BORDER" "$C_MENU" $((menu_w - 2)) "$_s" "$C_MENU_BORDER" "$C_RESET"
    fi
  done

  r=$((menu_row + ${#menu_items[@]} + 1))
  printf '\033[%s;%sH%s└%s┘%s' "$r" "$menu_col" "$C_MENU_BORDER" "$bar" "$C_RESET"
}

# 0 = on an item (menu_sel set), 2 = on chrome, 1 = outside
menu_hit() {
  local x=$1 y=$2
  local h inner
  h=$(menu_height)
  (( x >= menu_col && x < menu_col + menu_w && y >= menu_row && y < menu_row + h )) || return 1
  inner=$((y - menu_row - 1))
  (( inner >= 0 && inner < ${#menu_items[@]} )) || return 2
  if [[ -z ${menu_ids[inner]} && -z ${menu_items[inner]} ]]; then
    return 2
  fi
  menu_sel=$inner
  return 0
}

menu_hover() {
  local old=$menu_sel
  menu_hit "$1" "$2" || return
  (( menu_sel != old )) && draw_menu
}

menu_skip() {
  local i=$1
  [[ -z ${menu_ids[i]-} && -z ${menu_items[i]-} ]]
}

menu_move() {
  local n=${#menu_items[@]} d=$1 i
  (( n == 0 )) && return
  for (( i = 0; i < n; i++ )); do
    menu_sel=$((menu_sel + d))
    (( menu_sel < 0 )) && menu_sel=$((n - 1))
    (( menu_sel >= n )) && menu_sel=0
    menu_skip "$menu_sel" || return
  done
}

menu_first_item() {
  local i
  menu_sel=0
  for (( i = 0; i < ${#menu_items[@]}; i++ )); do
    if ! menu_skip "$i"; then
      menu_sel=$i
      return
    fi
  done
}

menu_parse_pairs() {
  menu_clear "${1-}"
  shift
  while (( $# >= 2 )); do
    [[ $1 == -- ]] && { shift; continue; }
    menu_add "$1" "$2"
    shift 2
  done
  menu_measure
  menu_first_item
}

menu_write_choice() {
  tmux set-option @ide-menu-choice "$1" 2>/dev/null || true
}

menu_cli_popup() {
  local title= key k2 k3 ch seq btn x y rest s
  while (( $# )); do
    case $1 in
      -T|--title) title=$2; shift 2 ;;
      *) break ;;
    esac
  done
  cols=40
  rows=12
  if s=$(stty size 2>/dev/null); then
    rows=${s% *}
    cols=${s#* }
  fi
  menu_parse_pairs "$title" "$@"
  menu_w=$cols
  menu_col=1
  menu_row=1
  menu_open=1

  printf '\033[?25l\033[?7l\033[?1003h\033[?1006h'
  trap 'printf "\033[?1003l\033[?1000l\033[?1006l\033[?25h\033[?7h\033[0m" 2>/dev/null || true' EXIT
  draw_menu

  while true; do
    if ! IFS= read -rsn1 -d '' key; then
      continue
    fi
    case $key in
      $'\n'|$'\r')
        menu_write_choice "${menu_ids[menu_sel]-}"
        exit 0
        ;;
      $'\x7f'|$'\b'|q|Q)
        exit 1
        ;;
      j)
        menu_move 1
        draw_menu
        continue
        ;;
      k)
        menu_move -1
        draw_menu
        continue
        ;;
    esac
    [[ $key == $'\e' ]] || continue
    IFS= read -rsn1 -d '' -t 0.01 k2 || exit 1
    [[ $k2 == '[' ]] || exit 1
    IFS= read -rsn1 -d '' -t 0.01 k3 || exit 1
    if [[ $k3 == '<' ]]; then
      seq=
      while IFS= read -rsn1 -d '' ch; do
        seq+=$ch
        [[ $ch == M || $ch == m ]] && break
      done
      [[ $seq == *m ]] && continue
      [[ $seq == *M ]] || continue
      btn=${seq%%;*}
      rest=${seq#*;}
      rest=${rest%M}
      x=${rest%%;*}
      y=${rest#*;}
      [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || continue
      case $btn in
        64) menu_move -1; draw_menu ;;
        65) menu_move 1; draw_menu ;;
        0|2)
          if menu_hit "$x" "$y"; then
            menu_write_choice "${menu_ids[menu_sel]-}"
            exit 0
          fi
          exit 1
          ;;
        *)
          if (( btn >= 32 && btn < 64 )); then
            menu_hover "$x" "$y"
          fi
          ;;
      esac
      continue
    fi
    case $k3 in
      A) menu_move -1; draw_menu ;;
      B) menu_move 1; draw_menu ;;
      C|$'\n')
        menu_write_choice "${menu_ids[menu_sel]-}"
        exit 0
        ;;
      I|O) ;;
      *) exit 1 ;;
    esac
  done
}

menu_cli_show() {
  local target= x=R y='#{popup_pane_top}' title= w h
  tmux set-option -u @ide-menu-choice 2>/dev/null || true
  while (( $# )); do
    case $1 in
      -t) target=$2; shift 2 ;;
      -x) x=$2; shift 2 ;;
      -y) y=$2; shift 2 ;;
      -T|--title) title=$2; shift 2 ;;
      --) shift; break ;;
      *) break ;;
    esac
  done
  [[ -n $target ]] || return 1
  cols=80
  rows=40
  menu_parse_pairs "$title" "$@"
  w=$menu_w
  h=$(menu_height)
  if [[ -n $target ]]; then
    tmux display-popup -t "$target" -x "$x" -y "$y" -w "$w" -h "$h" -B \
      -s "$C_MENU_POPUP" \
      -E \
      "$MENU_SELF" popup -T "$title" "$@"
  else
    tmux display-popup -x "$x" -y "$y" -w "$w" -h "$h" -B \
      -s "$C_MENU_POPUP" \
      -E \
      "$MENU_SELF" popup -T "$title" "$@"
  fi
}

menu_cli() {
  local cmd=${1-}
  shift || true
  case $cmd in
    show) menu_cli_show "$@" ;;
    popup) menu_cli_popup "$@" ;;
    *) exit 1 ;;
  esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  set -uo pipefail
  menu_cli "$@"
fi
