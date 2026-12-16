#!/usr/bin/env bash
# Copy stdin to the tmux buffer and the Windows clipboard.
set -uo pipefail
buf=$(cat)
printf '%s' "$buf" | tmux load-buffer - 2>/dev/null || true
if command -v clip.exe >/dev/null 2>&1; then
  # clip.exe treats stdin as the Windows OEM code page (CP437), so UTF-8
  # punctuation like ” becomes ΓÇ¥ unless we hand it UTF-16LE.
  if command -v iconv >/dev/null 2>&1; then
    printf '%s' "$buf" | iconv -f UTF-8 -t UTF-16LE | clip.exe >/dev/null 2>&1 || true
  else
    printf '%s' "$buf" | clip.exe >/dev/null 2>&1 || true
  fi
fi
