#!/usr/bin/env bash
# Branch + dirty marker for each content pane, from that pane's directory.
# Cached per directory so a refresh does not hammer git. Plain text only:
# header colors apply it. The stored value is cut to the columns left in
# that pane's title after the command and folder, not to a fixed length.
set -uo pipefail

cache_dir="${XDG_RUNTIME_DIR:-/tmp}/tmux-ide-git"
mkdir -p "$cache_dir"

branch_for() {
  local path=$1 cache key now ts out branch dirty
  key=$(printf '%s' "$path" | cksum | awk '{print $1}')
  cache="$cache_dir/$key"
  now=$(date +%s)
  if [[ -f $cache ]]; then
    ts=$(head -n1 "$cache" 2>/dev/null || echo 0)
    if [[ $ts =~ ^[0-9]+$ ]] && (( now - ts < 3 )); then
      tail -n1 "$cache"
      return 0
    fi
  fi

  out=
  if cd -- "$path" 2>/dev/null && timeout 0.2 git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    branch=$(timeout 0.2 git symbolic-ref --short HEAD 2>/dev/null || timeout 0.2 git rev-parse --short HEAD 2>/dev/null || true)
    branch=${branch//#/}
    branch=${branch//[/}
    branch=${branch//]/}
    branch=${branch//%/}
    if [[ -n $branch ]]; then
      dirty=
      timeout 0.2 git diff --quiet --ignore-submodules HEAD 2>/dev/null || dirty='*'
      out="${branch}${dirty}"
    fi
  fi

  printf '%s\n%s\n' "$now" "$out" >"$cache"
  printf '%s\n' "$out"
}

# prefix is the title text before "  branch", including the leading space
# the pane-border-format always inserts.
fit_branch() {
  local branch=$1 width=$2 prefix=$3 avail name
  [[ $width =~ ^[0-9]+$ ]] || return 0
  avail=$(( width - ${#prefix} - 2 ))
  (( avail >= 1 )) || return 0
  if (( ${#branch} <= avail )); then
    printf '%s\n' "$branch"
    return 0
  fi
  if [[ $branch == *\* ]]; then
    name=${branch%\*}
    if (( avail < 2 )); then
      printf '*\n'
      return 0
    fi
    printf '%s…*\n' "${name:0:avail-2}"
  else
    printf '%s…\n' "${branch:0:avail-1}"
  fi
}

update_panes() {
  local line id win width cmd tree keys edit path prefix out fitted rest pid

  # Wake trees started after browse.sh learned USR1. An older tree
  # still has the default signal and would exit, so leave it alone.
  local script_mtime now elapsed started
  script_mtime=$(stat -c %Y "$HOME/.tmux/filetree/browse.sh" 2>/dev/null || echo 0)
  now=$(date +%s)
  while IFS= read -r pid; do
    [[ $pid =~ ^[0-9]+$ ]] || continue
    elapsed=$(ps -o etimes= -p "$pid" 2>/dev/null | tr -d ' ')
    [[ $elapsed =~ ^[0-9]+$ ]] || continue
    started=$(( now - elapsed ))
    (( script_mtime > started )) && continue
    kill -USR1 "$pid" 2>/dev/null || true
  done < <(tmux list-panes -s -F '#{pane_pid} #{@filetree}' 2>/dev/null | awk '$2 == 1 { print $1 }')

  tmux list-windows -F '#{window_id}' 2>/dev/null | while IFS= read -r win; do
    [[ -n $win ]] || continue
    tmux set-option -wu -t "$win" @ide-git 2>/dev/null || true
    tmux set-option -wu -t "$win" @ide-window-dirty 2>/dev/null || true
  done

  # A marker on every field so empty values are not dropped. Path is last
  # and may contain '|'.
  tmux list-panes -s -F '#{pane_id}|#{window_id}|w=#{pane_width}|c=#{pane_current_command}|t=#{@filetree}|k=#{@filetree-hotkeys}|e=#{@filetree-edit-name}|p=#{pane_current_path}' 2>/dev/null \
    | while IFS= read -r line; do
        [[ -n $line ]] || continue
        id=${line%%|*}
        rest=${line#*|}
        win=${rest%%|*}
        rest=${rest#*|}
        width=${rest%%|*}; width=${width#w=}
        rest=${rest#*|}
        cmd=${rest%%|*}; cmd=${cmd#c=}
        rest=${rest#*|}
        tree=${rest%%|*}; tree=${tree#t=}
        rest=${rest#*|}
        keys=${rest%%|*}; keys=${keys#k=}
        rest=${rest#*|}
        edit=${rest%%|*}; edit=${edit#e=}
        rest=${rest#*|}
        path=${rest#p=}
        [[ $id == %* ]] || continue
        if [[ $tree == 1 || $keys == 1 || -z $path ]]; then
          tmux set-option -pu -t "$id" @ide-git 2>/dev/null || true
          continue
        fi
        if [[ -n $edit ]]; then
          prefix=" $edit"
        else
          prefix=" $cmd  ${path##*/}"
        fi
        out=$(branch_for "$path")
        if [[ -z $out ]]; then
          tmux set-option -pu -t "$id" @ide-git 2>/dev/null || true
          continue
        fi
        fitted=$(fit_branch "$out" "$width" "$prefix")
        if [[ -n $fitted ]]; then
          tmux set-option -p -t "$id" @ide-git "$fitted"
          if [[ $fitted == *\* ]]; then
            tmux set-option -w -t "$win" @ide-window-dirty 1
          fi
        else
          tmux set-option -pu -t "$id" @ide-git 2>/dev/null || true
        fi
      done
}

server=$(tmux display-message -p '#{pid}' 2>/dev/null || echo 0)
lock="${TMPDIR:-/tmp}/tmux-ide-git-run-${UID}-${server}"
if ! mkdir -- "$lock" 2>/dev/null; then
  holder=$(cat "$lock/pid" 2>/dev/null || true)
  if [[ -n $holder ]] && kill -0 "$holder" 2>/dev/null; then
    touch "$lock/again"
    exit 0
  fi
  rm -rf -- "$lock"
  mkdir -- "$lock" 2>/dev/null || exit 0
fi
echo $$ >"$lock/pid"
trap 'rm -rf -- "$lock"' EXIT

while true; do
  rm -f -- "$lock/again"
  update_panes
  [[ -e $lock/again ]] || break
done
