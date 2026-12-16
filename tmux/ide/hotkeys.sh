#!/usr/bin/env bash
# Cheat sheets for the keys pane (and shared detect). Sourced, not executed.

kind_from_pane() {
  local cmd=$1 mode=$2
  case $mode in
    copy-mode|copy-mode-vi|view-mode)
      FOCUS_KIND=copy
      return
      ;;
  esac
  case $cmd in
    vim|vi|nvim|view|vimdiff) FOCUS_KIND=vim ;;
    cursor-agent|agent) FOCUS_KIND=cursor ;;
    bash|zsh|fish|sh|dash|ash) FOCUS_KIND=shell ;;
    *) FOCUS_KIND=other ;;
  esac
}

hotkey_detect() {
  FOCUS_KIND=shell
  [[ -n ${TMUX_PANE-} ]] || return
  local active cmd tree keys mode main
  main=${TMUX_FILETREE_MAIN-}
  while IFS='|' read -r active cmd tree keys mode; do
    [[ $active == 1 ]] || continue
    if [[ $tree == 1 ]]; then
      FOCUS_KIND=tree
      return
    fi
    if [[ $keys == 1 ]]; then
      if [[ -n $main ]]; then
        cmd=$(tmux display-message -p -t "$main" '#{pane_current_command}' 2>/dev/null || true)
        mode=$(tmux display-message -p -t "$main" '#{pane_mode}' 2>/dev/null || true)
        kind_from_pane "$cmd" "$mode"
      fi
      return
    fi
    kind_from_pane "$cmd" "$mode"
    return
  done < <(tmux list-panes -t "$TMUX_PANE" -F '#{pane_active}|#{pane_current_command}|#{@filetree}|#{@filetree-hotkeys}|#{pane_mode}' 2>/dev/null)
}

hotkeys_for() {
  HK_TITLE=
  HK_LINES=()
  case $1 in
    tree)
      HK_TITLE='File tree'
      HK_LINES+=(
        'j k|move'
        'h l|collapse / expand'
        'Enter|open / cd'
        'u / click ↑|cd up'
        'click ↓|cd into folder'
        'click /|filter'
        '▸ / dbl-click|expand folder'
        'click ◀|collapse rail'
        'wheel / drag|scroll list'
        'q|collapse rail'
        '/|filter'
        '.|hidden files'
        'g G|top / bottom'
        ', right-click|menu'
        'r|reveal open file'
      )
      ;;
    vim)
      HK_TITLE='Vim'
      HK_LINES+=(
        'hjkl|move'
        ':w|save'
        ':q|quit'
        'gt gT|tabs'
        'C-w hjkl|windows'
        'C-n|NERDTree'
        'Space f|find file'
        'Space /|grep'
        ']q [q|quickfix'
        'Space gs|git'
        'Space r|reveal in tree'
        'Space h|clear search'
        'v y|visual / yank'
      )
      ;;
    cursor)
      HK_TITLE='Cursor agent'
      HK_LINES+=(
        'Enter|send prompt'
        'C-j|newline (tmux)'
        'S-Tab|Agent / Plan / Ask'
        'C-d C-d|quit'
        '/|commands'
        'C-r|review changes'
        'Up|prompt history'
      )
      ;;
    copy)
      HK_TITLE='Copy mode'
      HK_LINES+=(
        'v|character select'
        'V|line select'
        'C-v|block select'
        'y|copy and quit'
        'C-b ]|paste'
        'q|quit'
        '/ ?|search'
        'C-b [|enter copy-mode'
      )
      ;;
    shell)
      HK_TITLE='Shell'
      HK_LINES+=(
        'C-b hjkl|panes'
        'C-b L|last window'
        'C-b z|zoom'
        'C-b "|split down'
        'C-b %|split right'
        'C-b Tab|collapse / expand tree'
        'C-b BSpace|focus tree'
        'C-b f|find window'
        'C-d|EOF / exit'
      )
      ;;
    *)
      HK_TITLE='tmux'
      HK_LINES+=(
        'C-b hjkl|panes'
        'C-b L|last window'
        'C-b z|zoom'
        'C-b [|copy mode'
      )
      ;;
  esac
}
