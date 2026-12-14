#!/usr/bin/env bash
# Full process view. WSL opens the Windows monitor; Linux opens htop.

if grep -qi microsoft /proc/version 2>/dev/null; then
    if ! command -v wsltop.exe >/dev/null 2>&1; then
        printf 'wsltop.exe is not on PATH.\nRun ~/.files/setup.sh, then press enter.\n'
        read -r _
        exit 1
    fi
    exec wsltop.exe --interactive
fi

if ! command -v htop >/dev/null 2>&1; then
    printf 'htop is not installed.\nRun ~/.files/setup.sh, then press enter.\n'
    read -r _
    exit 1
fi
exec htop
