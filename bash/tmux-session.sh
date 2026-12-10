# Join one shared tmux session from a new WSL terminal tab.
# Sourced from ~/.bashrc (one line installed by setup.sh).
# A pane inside tmux, a noninteractive shell, or TMUX_SKIP=1 does nothing.
[ -n "${TMUX-}" ] && return 0
[ -n "${CURSOR_AGENT-}" ] && return 0
[ "${CURSOR_INVOKED_AS-}" = "cursor-agent" ] && return 0
[ "${TMUX_SKIP-}" = 1 ] && return 0
case $- in
  *i*) ;;
  *) return 0 ;;
esac
[ -t 1 ] || return 0
command -v tmux >/dev/null 2>&1 || return 0
exec tmux new-session -A -s main
