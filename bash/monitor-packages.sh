#!/usr/bin/env bash
# Install or remove the host monitor for this machine.
# WSL: winget package Adachi6k.wsltop (wsltop.exe).
# Linux: htop from the distro package manager.

monitor_is_wsl() {
    grep -qi microsoft /proc/version 2>/dev/null
}

monitor_install() {
    if monitor_is_wsl; then
        if command -v wsltop.exe >/dev/null 2>&1; then
            echo "wsltop.exe already installed"
            return 0
        fi
        if ! command -v winget.exe >/dev/null 2>&1; then
            echo "winget.exe is not on PATH, so wsltop.exe was not installed" >&2
            return 1
        fi
        echo "Installing wsltop.exe with winget"
        winget.exe install --id Adachi6k.wsltop --exact --source winget \
            --accept-package-agreements --accept-source-agreements \
            --disable-interactivity
        return $?
    fi

    if command -v htop >/dev/null 2>&1; then
        echo "htop already installed"
        return 0
    fi
    echo "Installing htop"
    if command -v apt-get >/dev/null 2>&1; then
        sudo apt-get update && sudo apt-get install -y htop
    elif command -v dnf >/dev/null 2>&1; then
        sudo dnf install -y htop
    elif command -v pacman >/dev/null 2>&1; then
        sudo pacman -S --noconfirm htop
    else
        echo "No apt-get, dnf, or pacman found, so htop was not installed" >&2
        return 1
    fi
}

monitor_uninstall() {
    local wsltop_bin="$HOME/.local/bin/wsltop"

    if monitor_is_wsl; then
        if command -v wsltop.exe >/dev/null 2>&1; then
            if ! command -v winget.exe >/dev/null 2>&1; then
                echo "winget.exe is not on PATH, so wsltop.exe was left installed" >&2
                return 1
            fi
            echo "Uninstalling wsltop.exe with winget"
            winget.exe uninstall --id Adachi6k.wsltop --exact --source winget \
                --accept-source-agreements --disable-interactivity
        else
            echo "wsltop.exe is not installed"
        fi
    elif command -v htop >/dev/null 2>&1; then
        echo "Removing htop"
        if command -v apt-get >/dev/null 2>&1; then
            sudo apt-get remove -y htop
        elif command -v dnf >/dev/null 2>&1; then
            sudo dnf remove -y htop
        elif command -v pacman >/dev/null 2>&1; then
            sudo pacman -R --noconfirm htop
        else
            echo "No apt-get, dnf, or pacman found, so htop was left installed" >&2
            return 1
        fi
    else
        echo "htop is not installed"
    fi

    # Earlier setup drops a Linux wsltop build here. The winget package does not.
    if [ -e "$wsltop_bin" ] || [ -L "$wsltop_bin" ]; then
        echo "Removing $wsltop_bin"
        rm -f "$wsltop_bin"
    fi
}
