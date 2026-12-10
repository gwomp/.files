# Bash startup for tmux panes.
# setup.sh links this to ~/.tmux/tmux-shell.sh. tmux runs it with
# `bash --rcfile` so ~/.bashrc stays untouched.
# The git refresh is started in a subshell, so the interactive shell
# does not track it and does not print "Done" after cd.

if [[ -f "$HOME/.bashrc" ]]; then
  # shellcheck disable=SC1091
  source "$HOME/.bashrc"
fi

# Aqua prompt. A failed command shows its status in red, and the pane
# title paints the command name red until the next success.
_tmux_git_pwd=
_tmux_git_prompt() {
  local status=$?
  if (( status == 0 )); then
    PS1='\[\e[38;2;102;204;204m\]❯\[\e[0m\] '
    tmux set-option -pu @ide-exit >/dev/null 2>&1 || true
  else
    PS1="\[\e[38;2;242;119;122m\]${status} ❯\[\e[0m\] "
    tmux set-option -p @ide-exit "$status" >/dev/null 2>&1 || true
  fi
  [[ ${PWD-} == "${_tmux_git_pwd-}" ]] && return 0
  _tmux_git_pwd=$PWD
  ( /home/cungaro/.tmux/ide/git-status.sh >/dev/null 2>&1 & )
}

if [[ -n ${TMUX-} ]]; then
  PROMPT_COMMAND="_tmux_git_prompt${PROMPT_COMMAND:+;$PROMPT_COMMAND}"
fi
