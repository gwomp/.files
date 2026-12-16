#!/usr/bin/env bash
# Scrollable hotkey cheat sheet. Lives under the file tree. Mouse wheel / j k.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/home/cungaro/.tmux/ide/hotkeys.sh
. "$DIR/hotkeys.sh"
# shellcheck source=/home/cungaro/.files/tmux/colors/Tomorrow-Night-Eighties.sh
. "${TMUX_IDE_COLORS:-$HOME/.files/tmux/colors/Tomorrow-Night-Eighties.sh}"

KEY=
rows=8
cols=40
resized=0
size_changed=0
scroll=0
last_kind=
old_stty=
FOCUS_KIND=
HK_TITLE=
HK_LINES=()

cleanup() {
  printf '\033[?1000l\033[?1004l\033[?1006l\033[?7h\033[?25h\033[?1049l\033[0m' 2>/dev/null || true
  [[ -n $old_stty ]] && stty "$old_stty" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 0' INT TERM
trap 'resized=1' WINCH

term_size() {
  local s r=0 c=0
  size_changed=0
  if [[ -n ${TMUX_PANE-} ]]; then
    s=$(tmux display-message -p -t "$TMUX_PANE" '#{pane_height} #{pane_width}' 2>/dev/null) || s=
  else
    s=
  fi
  if [[ $s =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
    r=${BASH_REMATCH[1]}
    c=${BASH_REMATCH[2]}
  else
    s=$(stty size 2>/dev/null) || s="8 40"
    r=${s% *}
    c=${s#* }
  fi
  [[ $r =~ ^[0-9]+$ ]] && (( r > 0 )) || r=$rows
  [[ $c =~ ^[0-9]+$ ]] && (( c > 0 )) || c=$cols
  if (( r != rows || c != cols )); then
    size_changed=1
    resized=1
  fi
  rows=$r
  cols=$c
}

trunc_right() {
  local max=$1
  if (( ${#_s} > max )); then
    if (( max <= 1 )); then
      _s=${_s:0:max}
    else
      _s="${_s:0:$((max - 1))}…"
    fi
  fi
}

clamp_scroll() {
  local n=${#HK_LINES[@]} vis=$((rows - 1))
  (( vis < 1 )) && vis=1
  (( n <= vis )) && { scroll=0; return; }
  local max=$((n - vis))
  (( scroll > max )) && scroll=$max
  (( scroll < 0 )) && scroll=0
}

render() {
  term_size
  hotkey_detect
  hotkeys_for "$FOCUS_KIND"
  last_kind=$FOCUS_KIND
  clamp_scroll
  local vis=$((rows - 1)) i idx line key desc keyw
  (( vis < 1 )) && vis=1
  (( keyw = cols / 3 ))
  (( keyw < 8 )) && keyw=8
  (( keyw > 14 )) && keyw=14
  if (( keyw + 6 > cols )); then
    keyw=6
  fi

  _s=$HK_TITLE
  trunc_right "$cols"
  printf '\033[1;1H%s%s%s\033[K' "$C_HEAD" "$_s" "$C_RESET"

  for (( i = 0; i < vis; i++ )); do
    idx=$((scroll + i))
    printf '\033[%s;1H' $((i + 2))
    if (( idx >= ${#HK_LINES[@]} )); then
      printf '\033[K'
      continue
    fi
    line=${HK_LINES[idx]}
    key=${line%%|*}
    desc=${line#*|}
    _s=$key
    trunc_right "$keyw"
    printf '%s%-*s%s' "$C_KEY" "$keyw" "$_s" "$C_RESET"
    _s=$desc
    trunc_right $((cols - keyw - 1))
    printf ' %s%s%s\033[K' "$C_DESC" "$_s" "$C_RESET"
  done
  printf '\033[J'
}

handle_mouse() {
  local seq=$1 btn
  [[ $seq == *M ]] || return
  btn=${seq%%;*}
  case $btn in
    64) scroll=$((scroll - 1)); clamp_scroll; render ;;
    65) scroll=$((scroll + 1)); clamp_scroll; render ;;
  esac
}

read_key() {
  local key k2 k3 ch seq
  KEY=TIMEOUT
  if ! IFS= read -rsn1 -d '' -t 1 key; then
    return
  fi
  case $key in
    $'\n'|$'\r') KEY=ENTER; return ;;
    j) KEY=DOWN; return ;;
    k) KEY=UP; return ;;
    g) KEY=TOP; return ;;
    G) KEY=BOT; return ;;
  esac
  [[ $key == $'\e' ]] || { KEY=$key; return; }
  IFS= read -rsn1 -d '' -t 0.01 k2 || { KEY=ESC; return; }
  [[ $k2 == '[' ]] || { KEY=ESC; return; }
  IFS= read -rsn1 -d '' -t 0.01 k3 || { KEY=ESC; return; }
  if [[ $k3 == '<' ]]; then
    seq=
    while IFS= read -rsn1 -d '' ch; do
      seq+=$ch
      [[ $ch == M || $ch == m ]] && break
    done
    handle_mouse "$seq"
    KEY=NOP
    return
  fi
  case $k3 in
    A) KEY=UP ;;
    B) KEY=DOWN ;;
    I) KEY=FOCUS_IN ;;
    O) KEY=FOCUS_OUT ;;
    5) KEY=PGUP; IFS= read -rsn1 -d '' -t 0.01 _ || true ;;
    6) KEY=PGDN; IFS= read -rsn1 -d '' -t 0.01 _ || true ;;
    *) KEY=ESC ;;
  esac
}

old_stty=$(stty -g 2>/dev/null || true)
stty -echo -icanon min 1 time 0 2>/dev/null || true
printf '\033[?1049h\033[?7l\033[?25l\033[?1000h\033[?1004h\033[?1006h'

term_size
render

while true; do
  if (( resized )); then
    resized=0
    render
  fi
  read_key
  case $KEY in
    TIMEOUT)
      term_size
      hotkey_detect
      if [[ $FOCUS_KIND != "$last_kind" ]] || (( size_changed )); then
        scroll=0
        render
      fi
      ;;
    UP|PGUP)
      scroll=$((scroll - 1))
      clamp_scroll
      render
      ;;
    DOWN|PGDN)
      scroll=$((scroll + 1))
      clamp_scroll
      render
      ;;
    TOP) scroll=0; render ;;
    BOT)
      scroll=9999
      clamp_scroll
      render
      ;;
    FOCUS_IN|FOCUS_OUT)
      term_size
      render
      ;;
    NOP|ESC) ;;
  esac
done
