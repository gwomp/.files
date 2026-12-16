#!/usr/bin/env bash
# Floating shell in the current pane's directory.
set -uo pipefail
cd -- "${1:-$HOME}" 2>/dev/null || cd -- "$HOME" || true
exec "${SHELL:-/bin/bash}"
