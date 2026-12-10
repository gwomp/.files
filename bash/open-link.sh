#!/usr/bin/env bash
# Open a pane-menu hyperlink in the Windows browser. http(s) and mailto only.
set -uo pipefail

url=${1-}
case $url in
  http://*|https://*|mailto:*) ;;
  *) exit 0 ;;
esac

cmd=/mnt/c/Windows/System32/cmd.exe
if command -v cmd.exe >/dev/null 2>&1; then
  cmd=cmd.exe
fi
"$cmd" /c start "" "$url" >/dev/null 2>&1 || true
