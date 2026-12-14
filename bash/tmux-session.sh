# Join session main from a new terminal tab on WSL or Linux.
# Sourced from ~/.bashrc (one line installed by setup.sh).
# A pane inside tmux, a noninteractive shell, or TMUX_SKIP=1 does nothing.
# If main is already attached in another terminal, this tab stays a shell.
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
if tmux has-session -t main 2>/dev/null \
    && [ -n "$(tmux list-clients -t main 2>/dev/null)" ]; then
    return 0
fi
exec tmux new-session -A -s main
