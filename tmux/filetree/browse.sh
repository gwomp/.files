#!/usr/bin/env bash
# Interactive file tree for the tmux sidebar. Keyboard + mouse.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAIN=${TMUX_FILETREE_MAIN-}

# shellcheck source=/home/cungaro/.files/tmux/colors/Tomorrow-Night-Eighties.sh
. "${TMUX_IDE_COLORS:-$HOME/.files/tmux/colors/Tomorrow-Night-Eighties.sh}"

# Shared context menu (hover, colors, box) — ~/.tmux/ide/menu.sh
# shellcheck source=/home/cungaro/.tmux/ide/menu.sh
. "$DIR/../ide/menu.sh"

declare -A expanded=()
declare -A seen_real=()
declare -A git_kind=()
MAX_DIR_ENTRIES=250
MAX_TREE_ENTRIES=4000
MAX_DEPTH=24
MAX_STAMP_STAT=40
entries=()
depths=()
kinds=()   # active_hdr | active_file | sep | dir | link | file
labels=()
index=0
active_open=1
active_files=()
scroll=0
hold_scroll=0
SB_ON=0
SB_THUMB_START=0
SB_THUMB_H=1
show_hidden=0
stamp=
old_stty=
KEY=
rows=24
cols=40
resized=0
size_changed=0
indents=()
menu_rel=
menu_kind=
menu_abs=
PROMPT_VAL=
filter=
filter_mode=0
pending_root=
pending_tries=0
shell_pane=$MAIN
sync_wake=0
# git-status.sh signals this on cd and on focus change. Default USR1
# would kill the tree, so the trap has to be installed before the loop.
trap 'sync_wake=1' USR1
header_str=
last_header_opt=
FRAME=
crumb_paths=()
crumb_x0=()
crumb_x1=()

sb_drag=0
SB_GRAB=0
TOOLBAR_ROW=1
RULE_ROW=2
LIST_TOP=3
LIST_VIS=1
DBLCLICK_MS=400
last_click_idx=-1
last_click_ms=0
NOW_MS=0
GIT_CH=
GIT_COL=
git_sig=0
git_epoch=0
git_pwd=
git_root=
git_pfx=
last_revealed=

cleanup() {
  printf '\033[?1002l\033[?1003l\033[?1000l\033[?1004l\033[?1006l\033[?7h\033[?25h\033[?1049l\033[0m' 2>/dev/null || true
  [[ -n $old_stty ]] && stty "$old_stty" 2>/dev/null || stty sane 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 0' INT TERM
trap 'resized=1' WINCH

init_indents() {
  local s='' d
  indents[0]=''
  for (( d = 1; d <= 32; d++ )); do
    s+='  '
    indents[d]=$s
  done
}

term_size() {
  local s r=0 c=0
  size_changed=0

  # Must target THIS pane. display-message without -t is the focused pane,
  # which is the editor after a click-away or a window switch.
  if [[ -n ${TMUX_PANE-} ]]; then
    s=$(tmux display-message -p -t "$TMUX_PANE" '#{pane_height} #{pane_width}' 2>/dev/null) || s=
  else
    s=
  fi
  if [[ $s =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
    r=${BASH_REMATCH[1]}
    c=${BASH_REMATCH[2]}
  else
    s=$(stty size 2>/dev/null) || s="24 40"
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
  sync_collapse_from_width
}

RAIL_MAX=7

is_rail() {
  (( cols <= RAIL_MAX ))
}

sync_collapse_from_width() {
  [[ -n ${TMUX_PANE-} ]] || return
  local flag
  flag=$(tmux show-options -pqv -t "$TMUX_PANE" @filetree-collapsed 2>/dev/null || true)
  if is_rail; then
    if [[ $flag != 1 ]]; then
      tmux set-option -p -t "$TMUX_PANE" @filetree-collapsed 1 2>/dev/null || true
      local win kid
      win=$(tmux display-message -p -t "$TMUX_PANE" '#{window_id}' 2>/dev/null || true)
      if [[ -n $win ]]; then
        while IFS= read -r kid; do
          [[ -n $kid ]] || continue
          tmux kill-pane -t "$kid" 2>/dev/null || true
        done < <(tmux list-panes -t "$win" -F '#{pane_id} #{@filetree-hotkeys}' 2>/dev/null | awk '$2 == 1 { print $1 }')
      fi
    fi
  elif [[ $flag == 1 ]]; then
    tmux set-option -pu -t "$TMUX_PANE" @filetree-collapsed 2>/dev/null || true
    "$DIR/ensure-hotkeys.sh" "$TMUX_PANE"
  fi
}

clear_interior_row() {
  # CUP + default spaces for every cell except the last column (tmux border).
  local sr=$1 inner
  inner=$((cols - 1))
  (( inner < 1 )) && inner=1
  FRAME+=$'\033['"$sr"';1H'$C_RESET
  local pad=
  printf -v pad '%*s' "$inner" ''
  FRAME+="$pad"
}

render_rail() {
  local i inner strip pad
  inner=$((cols - 1))
  (( inner < 1 )) && inner=1
  strip=1
  (( inner > 1 )) && strip=2
  pad=
  printf -v pad '%*s' "$strip" ''
  FRAME=
  for (( i = 1; i <= rows; i++ )); do
    # Wipe the whole line first (kills leftover selection bg in the last col)
    # then paint a 1–2 cell strip, never the last column, never a wide glyph.
    FRAME+=$'\033['"$i"';1H'$C_RESET$'\033[K'
    if (( i < rows )); then
      FRAME+=$'\033['"$i"';1H'"$C_RAIL"
      if (( i == 1 )); then
        FRAME+='▶'
        (( strip > 1 )) && FRAME+=' '
      else
        FRAME+="$pad"
      fi
      FRAME+=$C_RESET
    fi
  done
  FRAME+=$'\033[1;1H'
  printf '%s' "$FRAME"
  if [[ ${last_header_opt-} != '▶' ]]; then
    last_header_opt='▶'
    tmux set-option -p -t "${TMUX_PANE:-}" @filetree-header '▶' 2>/dev/null || true
  fi
}

expand_rail() {
  [[ -n $MAIN ]] || return
  "$DIR/toggle.sh" "$MAIN" focus
}

# Row 1 toolbar (↑ ↓ / filter / ◀ rail). Row 2 hairline. List starts row 3.
list_metrics() {
  TOOLBAR_ROW=1
  RULE_ROW=2
  LIST_TOP=3
  LIST_VIS=$((rows - LIST_TOP))
  (( LIST_VIS < 1 )) && LIST_VIS=1
}

BTN_MARK='◀'
UP_MARK='↑'
DOWN_MARK='↓'
BTN_W=1
BTN_START=0
BTN_END=0
BTN_HIT=0
UP_COL=2
UP_HIT0=1
UP_HIT1=3
DOWN_COL=4
DOWN_HIT0=4
DOWN_HIT1=5
FILTER_X0=5
FILTER_X1=5

# Left cluster stays off the split (tmux 3.4 steals right-edge clicks as
# border resize). Layout: " ↑ ↓ ◀ /filter…"
toolbar_metrics() {
  UP_COL=2
  UP_HIT0=1
  UP_HIT1=3
  DOWN_COL=4
  DOWN_HIT0=4
  DOWN_HIT1=5
  BTN_START=6
  BTN_END=6
  BTN_HIT=6
  FILTER_X0=8
  FILTER_X1=$((cols - 2))
  (( FILTER_X1 < FILTER_X0 )) && FILTER_X1=$FILTER_X0
}

hit_col() {
  local x=$1 lo=$2 hi=$3
  (( x >= lo && x <= hi )) && return 0
  (( x + 1 >= lo && x + 1 <= hi )) && return 0
  return 1
}

# ▸ / ▾ sit after a pad space and the depth indent. SGR x is 1-based.
disclosure_x() {
  local idx=$1
  local depth=${depths[idx]-0}
  local indent=${indents[depth]-}
  DISC_X=$((2 + ${#indent}))
}

hit_disclosure() {
  local x=$1 idx=$2
  local kind=${kinds[idx]-}
  [[ $kind == dir || $kind == active_hdr ]] || return 1
  disclosure_x "$idx"
  hit_col "$x" "$DISC_X" $((DISC_X + 1))
}

now_ms() {
  local s frac
  if [[ -n ${EPOCHREALTIME-} ]]; then
    s=$EPOCHREALTIME
    frac=${s#*.}000
    s=${s%.*}
    frac=${frac:0:3}
    NOW_MS=$((10#$s * 1000 + 10#$frac))
  else
    NOW_MS=$(date +%s%3N 2>/dev/null) || NOW_MS=0
  fi
}

is_double_click() {
  local idx=$1
  now_ms
  if (( idx == last_click_idx && NOW_MS >= last_click_ms && NOW_MS - last_click_ms <= DBLCLICK_MS )); then
    last_click_idx=-1
    last_click_ms=0
    return 0
  fi
  last_click_idx=$idx
  last_click_ms=$NOW_MS
  return 1
}

clear_click_clock() {
  last_click_idx=-1
  last_click_ms=0
}

emit_toolbar_row() {
  local color=$C_DIR down=$C_DIR fw kind
  FRAME+=$'\033['"$TOOLBAR_ROW"';1H'$'\033[K'
  toolbar_metrics
  [[ $PWD == / ]] && color=$C_HELP
  kind=${kinds[index]-}
  [[ $kind == dir ]] || down=$C_HELP
  FRAME+=" $color$UP_MARK $down$DOWN_MARK $C_HEAD$BTN_MARK $C_RESET"

  fw=$((FILTER_X1 - FILTER_X0 + 1))
  (( fw < 1 )) && fw=1
  if (( filter_mode )); then
    _s="${filter}█"
    color=$C_HEAD
  elif [[ -n $filter ]]; then
    _s=$filter
    color=$C_HEAD
  else
    _s='/'
    color=$C_HELP
  fi
  trunc_right "$fw"
  FRAME+=$'\033['"$TOOLBAR_ROW"';'"$FILTER_X0"'H'"$color$_s$C_RESET"
}

emit_rule_row() {
  local inner rule
  inner=$((cols - 1))
  (( inner < 1 )) && inner=1
  printf -v rule '%*s' "$inner" ''
  rule=${rule// /─}
  FRAME+=$'\033['"$RULE_ROW"';1H'$'\033[K'"$C_HELP$rule$C_RESET"
}

hit_collapse_btn() {
  local x=$1 y=$2
  list_metrics
  (( y == TOOLBAR_ROW )) || return 1
  toolbar_metrics
  hit_col "$x" "$BTN_HIT" $((BTN_HIT + 1))
}

hit_up_btn() {
  local x=$1 y=$2
  list_metrics
  (( y == TOOLBAR_ROW )) || return 1
  [[ $PWD != / ]] || return 1
  toolbar_metrics
  hit_col "$x" "$UP_HIT0" "$UP_HIT1"
}

hit_down_btn() {
  local x=$1 y=$2
  local kind=${kinds[index]-}
  list_metrics
  (( y == TOOLBAR_ROW )) || return 1
  [[ $kind == dir ]] || return 1
  toolbar_metrics
  hit_col "$x" "$DOWN_HIT0" "$DOWN_HIT1"
}

hit_filter_field() {
  local x=$1 y=$2
  list_metrics
  (( y == TOOLBAR_ROW )) || return 1
  toolbar_metrics
  hit_up_btn "$x" "$y" && return 1
  hit_down_btn "$x" "$y" && return 1
  hit_collapse_btn "$x" "$y" && return 1
  (( x >= FILTER_X0 && x <= FILTER_X1 ))
}

toolbar_go_up() {
  [[ $PWD != / ]] || return
  cd_here "$(dirname -- "$PWD")"
}

toolbar_go_down() {
  local kind=${kinds[index]-}
  [[ $kind == dir ]] || return
  sync_cd
}

toolbar_start_filter() {
  filter_mode=1
}

handle_toolbar_click() {
  local x=$1 y=$2
  if hit_up_btn "$x" "$y"; then
    filter_mode=0
    (( menu_open )) && close_menu
    toolbar_go_up
    return 0
  fi
  if hit_down_btn "$x" "$y"; then
    filter_mode=0
    (( menu_open )) && close_menu
    toolbar_go_down
    return 0
  fi
  if hit_collapse_btn "$x" "$y"; then
    filter_mode=0
    (( menu_open )) && close_menu
    request_close
    return 0
  fi
  if hit_filter_field "$x" "$y"; then
    toolbar_start_filter
    return 0
  fi
  return 1
}

# Overlay thumb in column cols-1. Column cols stays empty: writing it (or
# hugging it with ▐) makes tmux's border pipes flicker on every redraw.
# The empty last column is still a hit target, so drag feels flush to the split.
scroll_bar_metrics() {
  local n=${#entries[@]}
  local vis=$LIST_VIS
  SB_ON=0
  SB_THUMB_START=0
  SB_THUMB_H=1
  (( cols >= 5 && n > vis && vis > 0 )) || return
  SB_ON=1
  SB_THUMB_H=$((vis * vis / n))
  (( SB_THUMB_H < 1 )) && SB_THUMB_H=1
  (( SB_THUMB_H > vis )) && SB_THUMB_H=$vis
  local maxs=$((n - vis))
  if (( maxs <= 0 )); then
    SB_THUMB_START=0
  else
    SB_THUMB_START=$((scroll * (vis - SB_THUMB_H) / maxs))
  fi
}

hit_scrollbar() {
  local x=$1 y=$2
  list_metrics
  scroll_bar_metrics
  (( SB_ON )) || return 1
  (( y >= LIST_TOP && y < LIST_TOP + LIST_VIS )) || return 1
  (( x >= cols - 1 && x <= cols ))
}

scroll_view() {
  local delta=$1
  local n=${#entries[@]} vis maxs
  list_metrics
  vis=$LIST_VIS
  (( vis < 1 )) && vis=1
  maxs=$((n - vis))
  (( maxs < 0 )) && maxs=0
  scroll=$((scroll + delta))
  (( scroll > maxs )) && scroll=$maxs
  (( scroll < 0 )) && scroll=0
  hold_scroll=1
}

scroll_from_bar_y() {
  local y=$1
  local vis n maxs track i
  list_metrics
  scroll_bar_metrics
  vis=$LIST_VIS
  n=${#entries[@]}
  maxs=$((n - vis))
  (( maxs < 0 )) && maxs=0
  (( vis < 1 )) && vis=1
  i=$((y - LIST_TOP - SB_GRAB))
  (( i < 0 )) && i=0
  track=$((vis - SB_THUMB_H))
  (( track < 1 )) && track=1
  (( i > track )) && i=$track
  if (( maxs == 0 )); then
    scroll=0
  else
    scroll=$((i * maxs / track))
  fi
  (( scroll > maxs )) && scroll=$maxs
  (( scroll < 0 )) && scroll=0
  hold_scroll=1
}

start_scroll_drag() {
  local y=$1 i
  list_metrics
  scroll_bar_metrics
  i=$((y - LIST_TOP))
  (( i < 0 )) && i=0
  (( i >= LIST_VIS )) && i=$((LIST_VIS - 1))
  if (( i >= SB_THUMB_START && i < SB_THUMB_START + SB_THUMB_H )); then
    SB_GRAB=$((i - SB_THUMB_START))
  else
    SB_GRAB=$((SB_THUMB_H / 2))
  fi
  sb_drag=1
  scroll_from_bar_y "$y"
}

# Append one viewport row to FRAME. Never writes column $cols.
emit_list_row() {
  local i=$1 idx=$2
  local sr=$((LIST_TOP + i))
  if (( idx < 0 || idx >= ${#entries[@]} )); then
    FRAME+=$'\033['"$sr"';1H'$'\033[K'
    emit_thumb "$sr" "$i"
    return
  fi
  row_text "$idx"
  if (( idx == index )); then
    FRAME+=$'\033['"$sr"';1H'"$C_SEL"$'\033[K'"${_color} $_s"
    [[ -n $GIT_CH ]] && FRAME+=" $GIT_COL$GIT_CH"
    FRAME+=$C_RESET
  else
    FRAME+=$'\033['"$sr"';1H'$'\033[K'" $_color$_s"
    [[ -n $GIT_CH ]] && FRAME+=" $GIT_COL$GIT_CH"
    FRAME+=$C_RESET
  fi
  emit_thumb "$sr" "$i"
}

emit_thumb() {
  local sr=$1 i=$2
  (( SB_ON )) || return
  (( i >= SB_THUMB_START && i < SB_THUMB_START + SB_THUMB_H )) || return
  local c=$((cols - 1))
  (( c > 1 )) || return
  FRAME+=$'\033['"$sr"';'"$c"'H'"$C_SB"'█'"$C_RESET"
}

# Path header lives in the unclickable pane-border row.
sync_tree_header() {
  local n
  build_crumbs
  n=$header_str
  n=${n//#/}
  n=${n//[/}
  n=${n//]/}
  n=${n//%/%%}
  [[ $n == "$last_header_opt" ]] && return
  last_header_opt=$n
  [[ -n ${TMUX_PANE-} ]] || return
  tmux set-option -p -t "$TMUX_PANE" @filetree-header "$n" 2>/dev/null || true
}

trunc_right() {
  # in-place: _s, max in $1
  local max=$1
  if (( ${#_s} > max )); then
    if (( max <= 1 )); then
      _s=${_s:0:max}
    else
      _s="${_s:0:$((max - 1))}…"
    fi
  fi
}

trunc_left() {
  local max=$1
  if (( ${#_s} > max )); then
    _s="…${_s:$(( ${#_s} - max + 1 ))}"
  fi
}

list_dir() {
  command timeout -k 0.15 0.4 ls -1A --group-directories-first --color=never -- "$1" 2>/dev/null \
    | command head -n "$MAX_DIR_ENTRIES"
}

is_virtual_abs() {
  case $1 in
    /proc|/sys|/dev|/run|/proc/*|/sys/*|/dev/*|/run/*) return 0 ;;
  esac
  return 1
}

same_device_as_cwd() {
  local a b
  a=$(stat -c %d . 2>/dev/null) || return 0
  b=$(stat -c %d "$1" 2>/dev/null) || return 1
  (( a == b ))
}

add_children() {
  local parent=$1
  local depth=$2
  local listing_dir=${parent:-.}
  local item rel kind real n=0 abs

  (( depth > MAX_DEPTH )) && return
  (( ${#entries[@]} >= MAX_TREE_ENTRIES )) && return

  if [[ -n $parent ]]; then
    abs="$PWD/$parent"
    if is_virtual_abs "$abs"; then
      return
    fi
    if ! same_device_as_cwd "$listing_dir"; then
      return
    fi
  fi

  real=$(realpath -- "$listing_dir" 2>/dev/null) || real=
  if [[ -n $real ]]; then
    [[ -n ${seen_real[$real]+x} ]] && return
    seen_real[$real]=1
  fi

  while IFS= read -r item; do
    [[ -z $item ]] && continue
    (( n++ ))
    (( n > MAX_DIR_ENTRIES )) && break
    (( ${#entries[@]} >= MAX_TREE_ENTRIES )) && break
    if (( show_hidden == 0 )) && [[ $item == .* ]]; then
      continue
    fi
    if [[ -n $parent ]]; then
      rel="$parent/$item"
    else
      rel=$item
    fi
    if [[ -d $rel ]]; then
      kind=dir
    elif [[ -L $rel ]]; then
      kind=link
    else
      kind=file
    fi
    if [[ -n $filter ]]; then
      if ! leaf_matches "$item"; then
        if [[ $kind != dir || -z ${expanded[$rel]+x} ]]; then
          continue
        fi
      fi
    fi
    entries+=("$rel")
    depths+=("$depth")
    kinds+=("$kind")
    labels+=("$item")
    if [[ $kind == dir && -n ${expanded[$rel]+x} ]]; then
      add_children "$rel" $((depth + 1))
    fi
  done < <(list_dir "$listing_dir")
}

editor_alive() {
  local cmd tree keys
  while IFS=' ' read -r cmd tree keys; do
    [[ $tree == 1 || $keys == 1 ]] && continue
    case $cmd in
      vim|vi|nvim|view|vimdiff) return 0 ;;
    esac
  done < <(tmux list-panes -t "${TMUX_PANE:-}" -F '#{pane_current_command} #{@filetree} #{@filetree-hotkeys}' 2>/dev/null)
  return 1
}

load_active_files() {
  local raw p
  raw=$(tmux show-options -wv -t "${TMUX_PANE:-}" @filetree-tabs 2>/dev/null || true)
  active_files=()
  [[ -n $raw ]] || return 0
  raw=${raw//\\036/$'\x1e'}
  while IFS= read -r -d $'\x1e' p || [[ -n ${p-} ]]; do
    [[ -n $p ]] && active_files+=("$p")
  done < <(printf '%s' "$raw")
  if (( ${#active_files[@]} > 0 )) && ! editor_alive; then
    "$DIR/tabs.sh" sync
    active_files=()
  fi
}

git_kind_rank() {
  case $1 in
    conflict) KR=6 ;;
    mod) KR=5 ;;
    del) KR=4 ;;
    add) KR=3 ;;
    stg) KR=2 ;;
    untracked) KR=1 ;;
    *) KR=0 ;;
  esac
}

git_bump() {
  local rel=$1 kind=$2 KR1=0
  [[ -n $rel && -n $kind ]] || return
  git_kind_rank "$kind"
  if [[ -z ${git_kind[$rel]+x} ]]; then
    git_kind[$rel]=$kind
  else
    git_kind_rank "${git_kind[$rel]}"; KR1=$KR
    git_kind_rank "$kind"
    (( KR > KR1 )) && git_kind[$rel]=$kind
  fi
}

git_xy_kind() {
  local xy=$1 x=${1:0:1} y=${1:1:1}
  GK=
  [[ $xy == '!!' ]] && return
  if [[ $xy == '??' ]]; then
    GK=untracked
    return
  fi
  case $xy in
    UU|AA|DD|AU|UA|DU|UD) GK=conflict; return ;;
  esac
  if [[ $y == M || $y == T ]]; then
    GK=mod
    return
  fi
  if [[ $x == D || $y == D ]]; then
    GK=del
    return
  fi
  if [[ $x == M || $x == T || $x == R || $x == C ]]; then
    GK=stg
    return
  fi
  if [[ $x == A ]]; then
    GK=add
    return
  fi
}

git_tree_rel() {
  local path=$1
  path=${path%/}
  [[ -n $path ]] || return 1
  if [[ -z $git_pfx ]]; then
    GIT_REL=$path
    return 0
  fi
  if [[ $path == "$git_pfx"/* ]]; then
    GIT_REL=${path#"$git_pfx"/}
    return 0
  fi
  return 1
}

load_git_status() {
  local now rec xy path rel gr here d KR1
  now=$(date +%s)
  if [[ $PWD == "$git_pwd" ]] && (( now - git_epoch < 2 )); then
    return
  fi
  declare -A git_kind=()
  git_sig=0
  git_root=
  git_pfx=
  git_pwd=$PWD
  git_epoch=$now
  if ! timeout 0.2 git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    return
  fi
  git_root=$(timeout 0.2 git rev-parse --show-toplevel 2>/dev/null) || return
  [[ -n $git_root ]] || return
  gr=$(norm_path "$git_root")
  here=$(norm_path "$PWD")
  if [[ $here == "$gr" ]]; then
    git_pfx=
  elif [[ $here == "$gr"/* ]]; then
    git_pfx=${here#"$gr"/}
  else
    git_root=
    return
  fi
  while IFS= read -r -d '' rec; do
    (( ${#rec} >= 4 )) || continue
    xy=${rec:0:2}
    path=${rec:3}
    if [[ ${xy:0:1} == R || ${xy:0:1} == C ]]; then
      IFS= read -r -d '' path || true
    fi
    git_xy_kind "$xy"
    [[ -n $GK ]] || continue
    git_tree_rel "$path" || continue
    git_bump "$GIT_REL" "$GK"
    d=$GIT_REL
    while [[ $d == */* ]]; do
      d=${d%/*}
      git_bump "$d" "$GK"
    done
  done < <(timeout 0.35 git -C "$git_root" status --porcelain -z --untracked-files=normal 2>/dev/null)
  if (( ${#git_kind[@]} > 0 )); then
    git_sig=$(
      for k in "${!git_kind[@]}"; do
        printf '%s=%s\n' "$k" "${git_kind[$k]}"
      done | sort | cksum | awk '{print $1}'
    )
  fi
}

git_style() {
  case $1 in
    conflict) GIT_CH=U; GIT_COL=$C_GIT_D ;;
    mod) GIT_CH=M; GIT_COL=$C_GIT_M ;;
    stg) GIT_CH=M; GIT_COL=$C_GIT_S ;;
    del) GIT_CH=D; GIT_COL=$C_GIT_D ;;
    add) GIT_CH=A; GIT_COL=$C_GIT_S ;;
    untracked) GIT_CH='?'; GIT_COL=$C_GIT_Q ;;
    *) GIT_CH=; GIT_COL= ;;
  esac
}

git_glyph_for() {
  local idx=$1 name=${entries[idx]} kind=${kinds[idx]} rel here gr
  GIT_CH=
  GIT_COL=
  case $kind in
    dir|file|link) rel=$name ;;
    active_file)
      here=$(norm_path "$PWD")
      name=$(norm_path "$name")
      if [[ $name == "$here"/* ]]; then
        rel=${name#"$here"/}
      elif [[ -n $git_root ]]; then
        gr=$(norm_path "$git_root")
        [[ $name == "$gr"/* ]] || return
        rel=${name#"$gr"/}
        if [[ -n $git_pfx ]]; then
          [[ $rel == "$git_pfx"/* ]] || return
          rel=${rel#"$git_pfx"/}
        fi
      else
        return
      fi
      ;;
    *) return ;;
  esac
  [[ -n $rel && -n ${git_kind[$rel]+x} ]] || return
  git_style "${git_kind[$rel]}"
}

rebuild_tree() {
  local keep=${entries[index]-} n
  entries=()
  depths=()
  kinds=()
  labels=()

  seen_real=()
  load_git_status
  load_active_files
  if (( ${#active_files[@]} > 0 )); then
    entries+=(".active")
    depths+=(0)
    kinds+=("active_hdr")
    labels+=("Active")
    if (( active_open )); then
      for p in "${active_files[@]}"; do
        entries+=("$p")
        depths+=(1)
        kinds+=("active_file")
        labels+=("${p##*/}")
      done
    fi
    entries+=(".sep")
    depths+=(0)
    kinds+=("sep")
    labels+=("")
  fi

  add_children "" 0

  n=${#entries[@]}
  if (( n == 0 )); then
    index=0
    scroll=0
  else
    (( index >= n )) && index=$((n - 1))
    (( index < 0 )) && index=0
    if [[ -n $keep ]]; then
      select_rel "$keep" || select_rel ".active" || true
    fi
    skip_sep 1
  fi
}

tree_stamp() {
  local p t tabs vim n=0 cur
  load_git_status
  t=$(stat -c %Y . 2>/dev/null || echo 0)
  if (( ${#expanded[@]} > 0 )); then
    for p in "${!expanded[@]}"; do
      t+=",$(stat -c %Y "$p" 2>/dev/null || echo 0)"
      ((++n >= MAX_STAMP_STAT)) && break
    done
  fi
  tabs=$(tmux show-options -wv -t "${TMUX_PANE:-}" @filetree-tabs 2>/dev/null || true)
  cur=$(tmux show-options -wv -t "${TMUX_PANE:-}" @filetree-tab 2>/dev/null || true)
  if editor_alive; then vim=1; else vim=0; fi
  printf '%s' "$t|$active_open|$tabs|$cur|$vim|$git_sig"
}

ensure_visible() {
  list_metrics
  local vis=$LIST_VIS
  (( index < scroll )) && scroll=$index
  (( index >= scroll + vis )) && scroll=$((index - vis + 1))
  (( scroll < 0 )) && scroll=0
}

row_text() {
  # sets _s (text) and _color for entries[idx]
  local idx=$1
  local name=${entries[idx]}
  local depth=${depths[idx]}
  local kind=${kinds[idx]}
  local leaf=${labels[idx]}
  local indent=${indents[depth]-}
  local mark

  case $kind in
    active_hdr)
      _color=$C_HEAD
      if (( active_open )); then mark='▾'; else mark='▸'; fi
      _s="${indent}${mark} ${leaf}"
      ;;
    active_file)
      _color=$C_FILE
      _s="${indent}  ${leaf}"
      ;;
    sep)
      _color=$C_HELP
      _s='────────'
      ;;
    dir)
      _color=$C_DIR
      if [[ -n ${expanded[$name]+x} ]]; then
        mark='▾'
      else
        mark='▸'
      fi
      _s="${indent}${mark} ${leaf}/"
      ;;
    link)
      _color=$C_LINK
      _s="${indent}  ${leaf}@"
      ;;
    *)
      _color=$C_FILE
      _s="${indent}  ${leaf}"
      ;;
  esac
  GIT_CH=
  GIT_COL=
  git_glyph_for "$idx"
  local tw=$((cols - 2))
  (( SB_ON )) && tw=$((cols - 3))
  [[ -n $GIT_CH ]] && tw=$((tw - 2))
  (( tw < 1 )) && tw=1
  trunc_right "$tw"
}

paint_row() {
  local idx=$1
  list_metrics
  scroll_bar_metrics
  local screen_row=$((idx - scroll + LIST_TOP))
  (( screen_row < LIST_TOP || screen_row >= rows )) && return
  FRAME=
  emit_list_row $((screen_row - LIST_TOP)) "$idx"
  FRAME+=$'\033[1;1H'
  printf '%s' "$FRAME"
}

render() {
  if is_rail; then
    render_rail
    return
  fi
  (( hold_scroll )) || ensure_visible
  list_metrics
  scroll_bar_metrics
  local vis=$LIST_VIS
  sync_tree_header

  FRAME=
  emit_toolbar_row
  emit_rule_row

  local i idx sr
  for (( i = 0; i < vis; i++ )); do
    idx=$((scroll + i))
    emit_list_row "$i" "$idx"
  done
  # Rows the list loop skipped (always the last row) still hold the magenta
  # rail if we just expanded. Wipe the interior, not the last column.
  for (( sr = LIST_TOP + vis; sr <= rows; sr++ )); do
    clear_interior_row "$sr"
  done

  FRAME+=$'\033[1;1H'
  printf '%s' "$FRAME"
  (( menu_open )) && draw_menu
}

move() {
  local delta=$1 n=${#entries[@]}
  hold_scroll=0
  (( n == 0 )) && return
  index=$((index + delta))
  (( index < 0 )) && index=0
  (( index >= n )) && index=$((n - 1))
  if (( delta < 0 )); then
    skip_sep -1
  else
    skip_sep 1
  fi
}

skip_sep() {
  local dir=${1:-1} n=${#entries[@]}
  [[ ${kinds[index]-} == sep ]] || return
  if (( dir >= 0 )); then
    if (( index + 1 < n )); then
      index=$((index + 1))
    elif (( index > 0 )); then
      index=$((index - 1))
    fi
  else
    if (( index > 0 )); then
      index=$((index - 1))
    elif (( index + 1 < n )); then
      index=$((index + 1))
    fi
  fi
}

move_and_paint() {
  local old=$index old_scroll=$scroll
  move "$1"
  ensure_visible
  if (( scroll != old_scroll )); then
    render
  else
    paint_row "$old"
    paint_row "$index"
  fi
}

parent_index() {
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  local parent i
  if [[ $kind == active_file ]]; then
    for (( i = index - 1; i >= 0; i-- )); do
      if [[ ${kinds[i]} == active_hdr ]]; then
        PARENT_IDX=$i
        return 0
      fi
    done
    return 1
  fi
  parent=${name%/*}
  [[ $name == */* ]] || return 1
  for (( i = index - 1; i >= 0; i-- )); do
    if [[ ${entries[i]} == "$parent" ]]; then
      PARENT_IDX=$i
      return 0
    fi
  done
  return 1
}

toggle_expand() {
  local name=$1
  if [[ -n ${expanded[$name]+x} ]]; then
    unset "expanded[$name]"
  else
    expanded[$name]=1
  fi
  rebuild_tree
}

toggle_active() {
  active_open=$((1 - active_open))
  rebuild_tree
  stamp=$(tree_stamp)
}

open_listed_file() {
  local path=$1
  [[ -n $path && -n $MAIN ]] || return
  "$DIR/open.sh" "$path" || true
  rebuild_tree
  stamp=$(tree_stamp)
}

expand_folder() {
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  if [[ $kind == active_hdr ]]; then
    active_open=1
    rebuild_tree
    stamp=$(tree_stamp)
    return
  fi
  [[ $kind == dir && -n $name ]] || return
  [[ -n ${expanded[$name]+x} ]] && return
  expanded[$name]=1
  rebuild_tree
  stamp=$(tree_stamp)
}

collapse_folder() {
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  if [[ $kind == active_hdr ]]; then
    active_open=0
    rebuild_tree
    stamp=$(tree_stamp)
    return
  fi
  if [[ $kind == active_file ]] && parent_index; then
    index=$PARENT_IDX
    active_open=0
    rebuild_tree
    stamp=$(tree_stamp)
    return
  fi
  if [[ $kind == dir && -n $name && -n ${expanded[$name]+x} ]]; then
    unset "expanded[$name]"
    rebuild_tree
    stamp=$(tree_stamp)
    return
  fi
  if parent_index; then
    name=${entries[PARENT_IDX]}
    index=$PARENT_IDX
    if [[ -n ${expanded[$name]+x} ]]; then
      unset "expanded[$name]"
      rebuild_tree
      stamp=$(tree_stamp)
    fi
  fi
}

click_entry() {
  local x=${1-}
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  if [[ $kind == sep ]]; then
    clear_click_clock
    skip_sep 1
    return
  fi
  if [[ $kind == active_hdr ]]; then
    if [[ -n $x ]] && hit_disclosure "$x" "$index"; then
      clear_click_clock
      toggle_active
    else
      clear_click_clock
    fi
    return
  fi
  if [[ $kind == active_file ]]; then
    clear_click_clock
    open_listed_file "$name"
    return
  fi
  if [[ $kind == dir && -n $name ]]; then
    if [[ -n $x ]] && hit_disclosure "$x" "$index"; then
      clear_click_clock
      toggle_expand "$name"
      stamp=$(tree_stamp)
      return
    fi
    if [[ -n $x ]] && is_double_click "$index"; then
      toggle_expand "$name"
      stamp=$(tree_stamp)
    fi
    return
  fi
  clear_click_clock
}

enter_row() {
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  if [[ $kind == sep ]]; then
    skip_sep 1
    return
  fi
  if [[ $kind == active_hdr ]]; then
    toggle_active
    return
  fi
  if [[ $kind == active_file ]]; then
    open_listed_file "$name"
    return
  fi
  if [[ $kind == file || $kind == link ]]; then
    open_listed_file "$PWD/$name"
    return
  fi
  sync_cd
}

activate() {
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  if [[ $kind == sep ]]; then
    skip_sep 1
    return
  fi
  [[ -n $name ]] || return
  if [[ $kind == active_hdr ]]; then
    toggle_active
    return
  fi
  if [[ $kind == active_file ]]; then
    open_listed_file "$name"
    return
  fi
  if [[ $kind == dir ]]; then
    toggle_expand "$name"
    stamp=$(tree_stamp)
    return
  fi
  open_listed_file "$PWD/$name"
}

sync_cd() {
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  local target=$PWD
  if [[ $kind == active_hdr || $kind == active_file || $kind == sep ]]; then
    return
  fi
  if [[ $kind == dir && -n $name ]]; then
    target="$PWD/$name"
  elif [[ -n $name && $name == */* ]]; then
    target="$PWD/${name%/*}"
  fi
  cd_here "$target"
}

page() {
  list_metrics
  local vis=$LIST_VIS
  move $(( $1 * vis ))
}

go_parent() {
  local name=${entries[index]-}
  local kind=${kinds[index]-}
  if [[ $kind == active_hdr ]] && (( active_open )); then
    active_open=0
    rebuild_tree
    stamp=$(tree_stamp)
    return
  fi
  if [[ $kind == dir && -n ${expanded[$name]+x} ]]; then
    unset "expanded[$name]"
    rebuild_tree
    stamp=$(tree_stamp)
    return
  fi
  if parent_index; then
    index=$PARENT_IDX
    return
  fi
  if [[ $PWD != / ]]; then
    cd_here "$(dirname -- "$PWD")"
  fi
}

abs_path() {
  local rel=$1
  if [[ -z $rel || $rel == . ]]; then
    printf '%s' "$PWD"
  elif [[ $rel == .. ]]; then
    local parent
    parent=$(dirname -- "$PWD")
    printf '%s' "$parent"
  elif [[ $rel == /* ]]; then
    printf '%s' "$rel"
  else
    printf '%s' "$PWD/$rel"
  fi
}

leaf_matches() {
  local leaf=$1
  [[ -z $filter ]] && return 0
  local a=${leaf,,} b=${filter,,}
  [[ $a == *"$b"* ]]
}

norm_path() {
  local p=$1
  if command -v realpath >/dev/null 2>&1; then
    realpath -s -- "$p" 2>/dev/null || printf '%s' "$p"
  else
    printf '%s' "$p"
  fi
}

adopt_root() {
  local dest=$1 here
  dest=$(norm_path "$dest")
  [[ -d $dest ]] || return 1
  here=$(norm_path "$PWD")
  [[ $dest == "$here" ]] && return 0
  cd -- "$dest" || return 1
  expanded=()
  index=0
  scroll=0
  last_revealed=
  rebuild_tree
  stamp=$(tree_stamp)
}

shell_target() {
  local id cmd
  id=${shell_pane:-$MAIN}
  [[ -n $id ]] || return 1
  cmd=$(tmux display-message -p -t "$id" '#{pane_current_command}' 2>/dev/null) || return 1
  case $cmd in
    bash|zsh|fish|sh|dash|ash)
      printf '%s\n' "$id"
      return 0
      ;;
  esac
  [[ -n $MAIN ]] || return 1
  printf '%s\n' "$MAIN"
}

send_shell_cd() {
  local dest=$1 cmd target
  target=$(shell_target) || return 1
  cmd=$(tmux display-message -p -t "$target" '#{pane_current_command}' 2>/dev/null) || return 1
  case $cmd in
    bash|zsh|fish|sh|dash|ash)
      pending_root=$dest
      pending_tries=0
      tmux send-keys -t "$target" -l "cd $(printf '%q' "$dest")"
      tmux send-keys -t "$target" Enter
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

cd_here() {
  local dest=$1
  dest=$(norm_path "$dest")
  [[ -d $dest ]] || return
  send_shell_cd "$dest" || tmux display-message 'Main pane is not a shell — cd skipped'
  adopt_root "$dest"
}

# Remember the focused shell, then match its directory. Vim, the keys
# pane, and this tree do not retarget it. The directory listing runs
# only when the path actually changes.
follow_main_root() {
  local line id active cmd tree keys path main_path here pend
  local win
  win=$(tmux display-message -p -t "${TMUX_PANE:-}" '#{window_id}' 2>/dev/null) || return 0
  while IFS='|' read -r id active cmd tree keys path; do
    [[ $active == 1 ]] || continue
    [[ $id == "${TMUX_PANE:-}" || $tree == 1 || $keys == 1 ]] && break
    case $cmd in
      bash|zsh|fish|sh|dash|ash) shell_pane=$id ;;
    esac
    break
  done < <(tmux list-panes -t "$win" -F '#{pane_id}|#{pane_active}|#{pane_current_command}|#{@filetree}|#{@filetree-hotkeys}|#{pane_current_path}' 2>/dev/null)

  [[ -n ${shell_pane:-} ]] || return 0
  cmd=$(tmux display-message -p -t "$shell_pane" '#{pane_current_command}' 2>/dev/null) || return 0
  case $cmd in
    bash|zsh|fish|sh|dash|ash) ;;
    *) return 0 ;;
  esac
  main_path=$(tmux display-message -p -t "$shell_pane" '#{pane_current_path}' 2>/dev/null) || return 0
  [[ -n $main_path && -d $main_path ]] || return 0
  main_path=$(norm_path "$main_path")
  here=$(norm_path "$PWD")
  if [[ -n $pending_root ]]; then
    pend=$(norm_path "$pending_root")
    if [[ $main_path == "$pend" ]]; then
      pending_root=
      pending_tries=0
    else
      pending_tries=$((pending_tries + 1))
      (( pending_tries > 8 )) && { pending_root=; pending_tries=0; }
      return 0
    fi
  fi
  [[ $main_path == "$here" ]] && return 0
  adopt_root "$main_path"
}

apply_sync_wake() {
  local here
  (( sync_wake )) || return 1
  sync_wake=0
  here=$PWD
  follow_main_root
  if [[ $PWD != "$here" ]]; then
    render
  fi
  return 0
}

build_crumbs() {
  crumb_paths=()
  crumb_x0=()
  crumb_x1=()
  header_str=
  local p=$PWD
  local parts=() labels=() paths=() acc part
  local n vis_start col i start
  if [[ $p == / ]]; then
    header_str=/
    crumb_paths=("/")
    crumb_x0=(1)
    crumb_x1=(1)
    return
  fi
  p=${p%/}
  acc=
  IFS=/ read -ra parts <<< "${p#/}"
  for part in "${parts[@]}"; do
    acc="$acc/$part"
    labels+=("$part")
    paths+=("$acc")
  done
  n=${#labels[@]}
  (( n == 0 )) && { header_str=$PWD; return; }

  vis_start=0
  while true; do
    header_str=
    crumb_paths=()
    crumb_x0=()
    crumb_x1=()
    col=1
    if (( vis_start > 0 )); then
      header_str='…/'
      crumb_paths+=("$(dirname -- "${paths[vis_start]}")")
      crumb_x0+=(1)
      crumb_x1+=(1)
      col=3
    fi
    for (( i = vis_start; i < n; i++ )); do
      start=$col
      header_str+="${labels[i]}"
      col=$((col + ${#labels[i]}))
      crumb_paths+=("${paths[i]}")
      crumb_x0+=("$start")
      crumb_x1+=($((col - 1)))
      if (( i < n - 1 )); then
        header_str+='/'
        col=$((col + 1))
      fi
    done
    (( ${#header_str} <= cols || vis_start >= n - 1 )) && break
    vis_start=$((vis_start + 1))
  done
  if (( vis_start == 0 && ${#header_str} < cols )); then
    header_str="/$header_str"
    local j
    for (( j = 0; j < ${#crumb_x0[@]}; j++ )); do
      crumb_x0[j]=$((crumb_x0[j] + 1))
      crumb_x1[j]=$((crumb_x1[j] + 1))
    done
  fi
}

click_crumb() {
  local x=$1 i
  (( ${#crumb_paths[@]} == 0 )) && return
  for (( i = 0; i < ${#crumb_paths[@]}; i++ )); do
    if (( x >= crumb_x0[i] && x <= crumb_x1[i] )); then
      cd_here "${crumb_paths[i]}"
      return
    fi
  done
}

sidebar_focused() {
  [[ $(tmux display-message -p -t "${TMUX_PANE:-}" '#{pane_active}' 2>/dev/null) == 1 ]]
}

build_menu() {
  local rel=$1 kind=$2
  menu_clear
  menu_rel=$rel
  menu_kind=$kind
  menu_abs=$(abs_path "$rel")

  case $kind in
    active_hdr)
      menu_title='Active'
      if (( active_open )); then
        menu_add expand 'Collapse'
      else
        menu_add expand 'Expand'
      fi
      ;;
    active_file)
      menu_title=${rel##*/}
      menu_add open 'Open'
      menu_add copy 'Copy path'
      ;;
    dir)
      menu_title=${rel##*/}
      if [[ -n ${expanded[$rel]+x} ]]; then
        menu_add expand 'Collapse'
      else
        menu_add expand 'Expand'
      fi
      menu_add cd 'CD here'
      menu_add new_window 'New window'
      menu_add new_file 'New file'
      menu_add new_dir 'New folder'
      menu_add copy 'Copy path'
      menu_add rename 'Rename'
      menu_add delete 'Delete'
      ;;
    file|link)
      menu_title=${rel##*/}
      menu_add open 'Open'
      menu_add new_window 'New window'
      menu_add copy 'Copy path'
      menu_add rename 'Rename'
      menu_add delete 'Delete'
      ;;
    *)
      menu_title=${PWD##*/}
      [[ -n $menu_title ]] || menu_title=/
      menu_add new_file 'New file'
      menu_add new_dir 'New folder'
      if (( show_hidden )); then
        menu_add hidden 'Hide hidden'
      else
        menu_add hidden 'Show hidden'
      fi
      menu_add copy 'Copy path'
      ;;
  esac

  menu_measure
}

select_rel() {
  local want=$1 i
  for (( i = 0; i < ${#entries[@]}; i++ )); do
    if [[ ${entries[i]} == "$want" ]]; then
      index=$i
      ensure_visible
      return 0
    fi
  done
  return 1
}

reveal_path() {
  local abs=$1 here rel acc i
  local -a parts=()
  abs=$(norm_path "$abs")
  [[ -n $abs ]] || return 1
  here=$(norm_path "$PWD")
  filter=
  filter_mode=0
  hold_scroll=0
  if [[ $abs == "$here"/* ]]; then
    rel=${abs#"$here"/}
    IFS=/ read -ra parts <<< "$rel"
    acc=
    for (( i = 0; i < ${#parts[@]} - 1; i++ )); do
      if [[ -n $acc ]]; then
        acc="$acc/${parts[i]}"
      else
        acc=${parts[i]}
      fi
      expanded[$acc]=1
    done
    rebuild_tree
    if select_rel "$rel"; then
      skip_sep 1
      return 0
    fi
  fi
  if select_rel "$abs"; then
    skip_sep 1
    return 0
  fi
  return 1
}

reveal_current() {
  local cur
  if is_rail; then
    last_revealed=
    expand_rail
    return 0
  fi
  cur=$(tmux show-options -wv -t "${TMUX_PANE:-}" @filetree-tab 2>/dev/null || true)
  if [[ -z $cur ]]; then
    tmux display-message 'No editor file'
    return 1
  fi
  cur=$(norm_path "$cur")
  if reveal_path "$cur"; then
    last_revealed="$cur|$PWD"
    return 0
  fi
  last_revealed="$cur|$PWD"
  tmux display-message 'Not in this tree'
  return 1
}

maybe_reveal() {
  local cur key
  (( filter_mode || menu_open )) && return 1
  is_rail && return 1
  editor_alive || return 1
  cur=$(tmux show-options -wv -t "${TMUX_PANE:-}" @filetree-tab 2>/dev/null || true)
  [[ -n $cur ]] || return 1
  cur=$(norm_path "$cur")
  key="$cur|$PWD"
  [[ $key == "$last_revealed" ]] && return 1
  if reveal_path "$cur"; then
    last_revealed=$key
    return 0
  fi
  last_revealed=$key
  return 1
}

copy_path() {
  local p=$1
  tmux set-buffer -- "$p" 2>/dev/null || true
  tmux set-buffer -w -- "$p" 2>/dev/null || true
  if command -v clip.exe >/dev/null 2>&1; then
    printf '%s' "$p" | clip.exe >/dev/null 2>&1 || true
  fi
  tmux display-message 'Copied path'
}

# Swallow a CSI that started with ESC. Return 1 if the prompt should cancel
# (lone Esc or focus leaving the pane). Return 0 to keep prompting (mouse).
eat_esc_seq() {
  local k2 k3 ch
  IFS= read -rsn1 -d '' -t 0.02 k2 || return 1
  [[ $k2 == '[' ]] || return 1
  IFS= read -rsn1 -d '' -t 0.02 k3 || return 1
  case $k3 in
    '<')
      while IFS= read -rsn1 -d '' ch; do
        [[ $ch == M || $ch == m ]] && break
      done
      return 0
      ;;
    I) return 0 ;;
    O) return 1 ;;
    *) return 1 ;;
  esac
}

drain_pending() {
  local ch
  while IFS= read -rsn1 -d '' -t 0.04 ch; do
    if [[ $ch == $'\e' ]]; then
      eat_esc_seq || true
    fi
  done
}

prompt_line() {
  local title=$1 default=${2-} ch
  PROMPT_VAL=
  local buf=$default
  term_size
  drain_pending
  render
  while true; do
    _s="$title $buf█"
    trunc_right "$cols"
    printf '\033[%s;1H%s%s%s\033[K' "$rows" "$C_HEAD" "$_s" "$C_RESET"
    IFS= read -rsn1 -d '' ch || continue
    case $ch in
      $'\n'|$'\r')
        PROMPT_VAL=$buf
        return 0
        ;;
      $'\x7f'|$'\b')
        [[ -n $buf ]] && buf=${buf%?}
        ;;
      $'\e')
        eat_esc_seq || return 1
        ;;
      *)
        [[ $ch =~ ^[[:print:]]$ ]] && buf+=$ch
        ;;
    esac
  done
}

confirm_line() {
  local title=$1 ch
  term_size
  drain_pending
  render
  _s="$title [y/n]"
  trunc_right "$cols"
  printf '\033[%s;1H%s%s%s\033[K' "$rows" "$C_HEAD" "$_s" "$C_RESET"
  while true; do
    IFS= read -rsn1 -d '' ch || continue
    case $ch in
      y|Y) return 0 ;;
      n|N) return 1 ;;
      $'\e')
        eat_esc_seq || return 1
        _s="$title [y/n]"
        trunc_right "$cols"
        printf '\033[%s;1H%s%s%s\033[K' "$rows" "$C_HEAD" "$_s" "$C_RESET"
        ;;
    esac
  done
}

valid_name() {
  [[ -n $1 && $1 != . && $1 != .. && $1 != */* ]]
}

parent_rel() {
  local rel=$1
  if [[ $rel == */* ]]; then
    printf '%s' "${rel%/*}"
  else
    printf '%s' .
  fi
}

join_rel() {
  local dir=$1 name=$2
  if [[ -z $dir || $dir == . ]]; then
    printf '%s' "$name"
  else
    printf '%s' "$dir/$name"
  fi
}

action_new_file() {
  local dir=$1 dest
  prompt_line 'New file:' '' || return
  valid_name "$PROMPT_VAL" || { tmux display-message 'Invalid name'; return; }
  dest=$(join_rel "$dir" "$PROMPT_VAL")
  [[ -e $dest ]] && { tmux display-message 'Already exists'; return; }
  if ! printf '' >"$dest" 2>/dev/null; then
    tmux display-message 'Could not create file'
    return
  fi
  [[ $dir != . && -n $dir ]] && expanded[$dir]=1
  rebuild_tree
  stamp=$(tree_stamp)
  select_rel "$dest" || true
}

action_new_dir() {
  local dir=$1 dest
  prompt_line 'New folder:' '' || return
  valid_name "$PROMPT_VAL" || { tmux display-message 'Invalid name'; return; }
  dest=$(join_rel "$dir" "$PROMPT_VAL")
  [[ -e $dest ]] && { tmux display-message 'Already exists'; return; }
  if ! mkdir -- "$dest" 2>/dev/null; then
    tmux display-message 'Could not create folder'
    return
  fi
  [[ $dir != . && -n $dir ]] && expanded[$dir]=1
  rebuild_tree
  stamp=$(tree_stamp)
  select_rel "$dest" || true
}

action_rename() {
  local rel=$1 dest name
  name=${rel##*/}
  prompt_line 'Rename:' "$name" || return
  valid_name "$PROMPT_VAL" || { tmux display-message 'Invalid name'; return; }
  dest=$(join_rel "$(parent_rel "$rel")" "$PROMPT_VAL")
  [[ $dest == "$rel" ]] && return
  [[ -e $dest ]] && { tmux display-message 'Already exists'; return; }
  if ! mv -- "$rel" "$dest" 2>/dev/null; then
    tmux display-message 'Rename failed'
    return
  fi
  if [[ -n ${expanded[$rel]+x} ]]; then
    unset "expanded[$rel]"
    expanded[$dest]=1
  fi
  rebuild_tree
  stamp=$(tree_stamp)
  select_rel "$dest" || true
}

action_delete() {
  local rel=$1
  local leaf=${rel##*/}
  if [[ -d $rel ]]; then
    confirm_line "Delete folder $leaf?" || return
    rm -r -- "$rel" 2>/dev/null || { tmux display-message 'Delete failed'; return; }
  else
    confirm_line "Delete $leaf?" || return
    rm -- "$rel" 2>/dev/null || { tmux display-message 'Delete failed'; return; }
  fi
  unset "expanded[$rel]"
  rebuild_tree
  stamp=$(tree_stamp)
}

run_menu_action() {
  local id=${menu_ids[menu_sel]-}
  local rel=$menu_rel kind=$menu_kind abs=$menu_abs
  local dir
  close_menu
  case $id in
    open)
      activate
      ;;
    expand)
      if [[ $kind == active_hdr ]]; then
        toggle_active
      else
        toggle_expand "$rel"
        stamp=$(tree_stamp)
      fi
      ;;
    go_up)
      activate
      ;;
    cd)
      cd_here "$abs"
      ;;
    copy)
      copy_path "$abs"
      ;;
    new_window)
      if [[ $kind == dir ]]; then
        tmux new-window -a -c "$abs"
      else
        tmux new-window -a -c "$(dirname -- "$abs")" -- "${EDITOR:-vim}" "$abs"
      fi
      ;;
    new_file)
      if [[ $kind == dir ]]; then
        dir=$rel
      elif [[ $kind == file || $kind == link ]]; then
        dir=$(parent_rel "$rel")
      else
        dir=.
      fi
      action_new_file "$dir"
      ;;
    new_dir)
      if [[ $kind == dir ]]; then
        dir=$rel
      elif [[ $kind == file || $kind == link ]]; then
        dir=$(parent_rel "$rel")
      else
        dir=.
      fi
      action_new_dir "$dir"
      ;;
    rename)
      action_rename "$rel"
      ;;
    delete)
      action_delete "$rel"
      ;;
    hidden)
      show_hidden=$((1 - show_hidden))
      rebuild_tree
      stamp=$(tree_stamp)
      ;;
  esac
}

open_menu_for_index() {
  local idx=$1 x=$2 y=$3
  local old_index=$index old_scroll=$scroll was_open=$menu_open
  if (( idx < 0 || idx >= ${#entries[@]} )); then
    build_menu . pwd
  else
    index=$idx
    hold_scroll=0
    ensure_visible
    build_menu "${entries[idx]}" "${kinds[idx]}"
  fi
  place_menu "$x" "$y"
  menu_show
  # Overlay only. A full redraw flashes the tree before the box lands.
  if (( was_open || scroll != old_scroll )); then
    render
  else
    if (( index != old_index )); then
      paint_row "$old_index"
      paint_row "$index"
    fi
    draw_menu
  fi
}

open_context_menu() {
  list_metrics
  local y=$((index - scroll + LIST_TOP))
  local x=2
  (( y < 1 )) && y=1
  (( y > rows )) && y=$rows
  open_menu_for_index "$index" "$x" "$y"
}

handle_mouse() {
  local seq=$1
  # Release (m) must not full-redraw — that flashes the tree. Click-out is a
  # later press (btn 0), not this mouse-up.
  if [[ $seq == *m ]]; then
    sb_drag=0
    KEY=NOP
    return
  fi
  [[ $seq == *M ]] || return
  local body=${seq%M}
  local btn=${body%%;*}
  local rest=${body#*;}
  local x=${rest%%;*}
  local y=${rest#*;}

  [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || return

  term_size
  if is_rail; then
    case $btn in
      0|2) expand_rail ;;
    esac
    KEY=NOP
    return
  fi

  case $btn in
    64)
      if (( menu_open )); then
        menu_move -1
        draw_menu
        KEY=NOP
      else
        scroll_view -3
        KEY=MOUSE
      fi
      return
      ;;
    65)
      if (( menu_open )); then
        menu_move 1
        draw_menu
        KEY=NOP
      else
        scroll_view 3
        KEY=MOUSE
      fi
      return
      ;;
    2)
      if hit_collapse_btn "$x" "$y"; then
        request_close
        KEY=NOP
        return
      fi
      list_metrics
      if (( y < LIST_TOP || y >= rows )); then
        open_menu_for_index -1 "$x" "$y"
      else
        local idx=$((scroll + y - LIST_TOP))
        open_menu_for_index "$idx" "$x" "$y"
      fi
      KEY=NOP
      return
      ;;
    0)
      if handle_toolbar_click "$x" "$y"; then
        return
      fi
      list_metrics
      if (( menu_open )); then
        local hit
        menu_hit "$x" "$y"
        hit=$?
        if (( hit == 0 )); then
          run_menu_action
          KEY=MOUSE
        elif (( hit == 2 )); then
          KEY=NOP
        else
          close_menu
          if hit_scrollbar "$x" "$y"; then
            start_scroll_drag "$y"
            return
          fi
          if (( y >= LIST_TOP && y < rows )); then
            local idx=$((scroll + y - LIST_TOP))
            if (( idx >= 0 && idx < ${#entries[@]} )); then
              hold_scroll=0
              index=$idx
              click_entry "$x"
            fi
          fi
          KEY=MOUSE
        fi
        return
      fi
      if hit_scrollbar "$x" "$y"; then
        start_scroll_drag "$y"
        return
      fi
      if (( y < LIST_TOP || y >= rows )); then
        return
      fi
      filter_mode=0
      local idx=$((scroll + y - LIST_TOP))
      (( idx < 0 || idx >= ${#entries[@]} )) && return
      hold_scroll=0
      index=$idx
      click_entry "$x"
      ;;
    *)
      if (( sb_drag && btn >= 32 && btn < 64 )); then
        scroll_from_bar_y "$y"
        return
      fi
      if (( menu_open && btn >= 32 && btn < 64 )); then
        menu_hover "$x" "$y"
        KEY=NOP
      fi
      return
      ;;
  esac
}

read_key() {
  local key k2 k3 ch seq wait=1
  KEY=TIMEOUT
  (( menu_open || filter_mode || sb_drag )) && wait=0.05
  # -d '' so newline/CR are real keys, not read delimiters
  if ! IFS= read -rsn1 -d '' -t "$wait" key; then
    return
  fi

  case $key in
    $'\n'|$'\r') KEY=ENTER; return ;;
    $'\x7f'|$'\b') KEY=BACKSPACE; return ;;
  esac

  if [[ $key != $'\e' ]]; then
    KEY=$key
    return
  fi

  IFS= read -rsn1 -d '' -t 0.05 k2 || { KEY=ESC; return; }
  if [[ $k2 != '[' ]]; then
    KEY=ESC
    return
  fi
  IFS= read -rsn1 -d '' -t 0.05 k3 || { KEY=ESC; return; }
  if [[ $k3 == '<' ]]; then
    seq=
    while IFS= read -rsn1 -d '' ch; do
      seq+=$ch
      [[ $ch == M || $ch == m ]] && break
    done
    handle_mouse "$seq"
    [[ $KEY == NOP ]] && return
    KEY=MOUSE
    return
  fi
  case $k3 in
    A) KEY=UP ;;
    B) KEY=DOWN ;;
    C) KEY=RIGHT ;;
    D) KEY=LEFT ;;
    I) KEY=FOCUS_IN ;;
    O) KEY=FOCUS_OUT ;;
    5)
      IFS= read -rsn1 -d '' -t 0.01 _ || true
      KEY=PGUP
      ;;
    6)
      IFS= read -rsn1 -d '' -t 0.01 _ || true
      KEY=PGDN
      ;;
    *) KEY=ESC ;;
  esac
}

request_close() {
  if [[ -n $MAIN ]] && tmux list-panes -a -F '#{pane_id}' | grep -qx -- "$MAIN"; then
    "$DIR/toggle.sh" "$MAIN"
  else
    tmux kill-window -t "${TMUX_PANE:-}"
    exit 0
  fi
}

old_stty=$(stty -g 2>/dev/null || true)
stty -echo -icanon min 1 time 0 2>/dev/null || stty -echo -icanon 2>/dev/null || true
# 1049 = alt screen, 7l = no wrap (wrap makes mouse rows lie),
# 1000 = clicks/wheel, 1002 = drag while held, 1004 = focus, 1006 = SGR coords.
printf '\033[?1049h\033[?7l\033[?25l\033[?1000h\033[?1002h\033[?1004h\033[?1006h'

init_indents
term_size
rebuild_tree
maybe_reveal || true
stamp=$(tree_stamp)
render

while true; do
  if (( resized )); then
    term_size
    resized=0
    render
  fi

  read_key
  if (( filter_mode )); then
    case $KEY in
      TIMEOUT)
        apply_sync_wake && continue
        term_size
        here=$PWD
        follow_main_root
        if [[ $PWD != "$here" ]] || (( size_changed )); then
          resized=0
          render
        fi
        ;;
      ESC)
        filter_mode=0
        filter=
        rebuild_tree
        stamp=$(tree_stamp)
        render
        ;;
      ENTER)
        filter_mode=0
        render
        ;;
      BACKSPACE)
        [[ -n $filter ]] && filter=${filter%?}
        rebuild_tree
        render
        ;;
      MOUSE) render ;;
      FOCUS_IN)
        term_size
        (( size_changed )) && render
        ;;
      FOCUS_OUT)
        filter_mode=0
        sb_drag=0
        render
        ;;
      j|DOWN) move_and_paint 1 ;;
      k|UP) move_and_paint -1 ;;
      q|Q) request_close ;;
      *)
        if [[ $KEY =~ ^[[:print:]]$ ]]; then
          filter+=$KEY
          rebuild_tree
          render
        fi
        ;;
    esac
    continue
  fi
  if (( menu_open )); then
    case $KEY in
      TIMEOUT)
        term_size
        if (( size_changed )); then
          resized=0
          render
        fi
        sidebar_focused || { close_menu; render; }
        ;;
      FOCUS_OUT)
        close_menu
        sb_drag=0
        render
        ;;
      FOCUS_IN)
        term_size
        (( size_changed )) && render
        ;;
      NOP) ;;
      MOUSE) render ;;
      j|DOWN) menu_move 1; draw_menu ;;
      k|UP) menu_move -1; draw_menu ;;
      ENTER|l|RIGHT) run_menu_action; render ;;
      ESC|q|Q|h|BACKSPACE|LEFT|,) close_menu; render ;;
      *) ;;
    esac
    continue
  fi
  case $KEY in
    TIMEOUT)
      if (( sb_drag )); then
        continue
      fi
      apply_sync_wake && continue
      term_size
      if is_rail; then
        if (( size_changed || resized )); then
          resized=0
          render
        fi
        continue
      fi
      here=$PWD
      follow_main_root
      if maybe_reveal; then
        stamp=$(tree_stamp)
        resized=0
        render
      elif [[ $PWD != "$here" ]]; then
        resized=0
        render
      else
        now=$(tree_stamp)
        if [[ $now != "$stamp" ]]; then
          stamp=$now
          rebuild_tree
          render
        elif (( size_changed || resized )); then
          resized=0
          render
        fi
      fi
      ;;
    NOP) ;;
    MOUSE) render ;;
    FOCUS_IN)
      term_size
      (( size_changed )) && render
      ;;
    FOCUS_OUT)
      sb_drag=0
      ;;
    q|Q) request_close ;;
    .)
      show_hidden=$((1 - show_hidden))
      rebuild_tree
      stamp=$(tree_stamp)
      render
      ;;
    c)
      sync_cd
      render
      ;;
    u|U)
      toolbar_go_up
      render
      ;;
    /)
      filter_mode=1
      render
      ;;
    j|DOWN) move_and_paint 1 ;;
    k|UP) move_and_paint -1 ;;
    ENTER)
      enter_row
      render
      ;;
    l|RIGHT) expand_folder; render ;;
    h|LEFT) collapse_folder; render ;;
    BACKSPACE)
      go_parent
      render
      ;;
    PGUP) page -1; render ;;
    PGDN) page 1; render ;;
    g) hold_scroll=0; index=0; skip_sep 1; render ;;
    G) hold_scroll=0; index=$((${#entries[@]} - 1)); skip_sep -1; render ;;
    ,) open_context_menu ;;
    r|R)
      reveal_current && render
      ;;
    ESC) ;;
    *) ;;
  esac
done
