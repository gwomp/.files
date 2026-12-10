#!/usr/bin/env bash
# Git status and recent commits for the popup's working directory.
set -uo pipefail

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  printf 'Not a git repository.\n\nPress enter to close.\n'
  read -r _
  exit 0
fi

# shellcheck disable=SC1091
source /home/cungaro/.files/tmux/colors/Tomorrow-Night-Eighties.sh

printf '%b\n' "${C_HEAD}status${C_RESET}"
git status -sb
printf '\n%b\n' "${C_HEAD}log${C_RESET}"
git log --oneline --decorate -n 30
printf '\nPress enter to close.\n'
read -r _
