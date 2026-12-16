#!/usr/bin/env bash
# Install or remove the host monitor for this machine.
# WSL: winget package Adachi6k.wsltop (wsltop.exe).
# Linux: htop from the distro package manager.

monitor_is_wsl() {
    grep -qi microsoft /proc/version 2>/dev/null
}

# winget adds wsltop.exe to the Windows user PATH. An already-open WSL
# session keeps the PATH it started with, so also link it into ~/.local/bin.
link_wsltop_exe() {
    local exe dest profile

    dest="$HOME/.local/bin/wsltop.exe"
    if command -v wsltop.exe >/dev/null 2>&1; then
        exe=$(command -v wsltop.exe)
    elif command -v powershell.exe >/dev/null 2>&1; then
        profile=$(powershell.exe -NoProfile -Command '[Environment]::GetFolderPath("UserProfile")' | tr -d '\r')
        profile=$(wslpath "$profile" 2>/dev/null || true)
        if [ -n "$profile" ]; then
            exe=$(find "$profile/AppData/Local/Microsoft/WinGet/Packages" -type f -name wsltop.exe -path '*Adachi6k.wsltop*' 2>/dev/null | head -n 1)
        fi
    fi
    if [ -z "${exe:-}" ] || [ ! -f "$exe" ]; then
        echo "wsltop.exe is installed. Open a new terminal so PATH picks it up."
        return 0
    fi
    mkdir -p "$HOME/.local/bin"
    if [ -L "$dest" ] && [ "$(readlink -f "$dest" 2>/dev/null)" = "$(readlink -f "$exe")" ]; then
        echo "wsltop.exe already linked at $dest"
        return 0
    fi
    ln -sfn "$exe" "$dest"
    echo "Linked $dest"
    echo "Open a new terminal if this shell does not see wsltop.exe yet."
}

monitor_install() {
    if monitor_is_wsl; then
        if ! command -v wsltop.exe >/dev/null 2>&1; then
            if ! command -v winget.exe >/dev/null 2>&1; then
                echo "winget.exe is not on PATH, so wsltop.exe was not installed" >&2
                return 1
            fi
            echo "Installing wsltop.exe with winget"
            winget.exe install --id Adachi6k.wsltop --exact --source winget \
                --accept-package-agreements --accept-source-agreements \
                --disable-interactivity || return $?
        else
            echo "wsltop.exe already installed"
        fi
        link_wsltop_exe
        return 0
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
    local wsltop_exe="$HOME/.local/bin/wsltop.exe"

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
    if [ -e "$wsltop_exe" ] || [ -L "$wsltop_exe" ]; then
        echo "Removing $wsltop_exe"
        rm -f "$wsltop_exe"
    fi
}
