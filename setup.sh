#!/bin/bash

# Setup script for dotfiles
# Creates symlinks to configuration files, backing up existing files first.
# Safe to run again: existing links and the bashrc hook are left in place.
# Also installs wsltop.exe on WSL, or htop on Linux.
# On WSL, stops Windows from writing new Zone.Identifier streams.

set -e  # Exit on error

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$SCRIPT_DIR/.backups"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# Create backup directory if it doesn't exist
mkdir -p "$BACKUP_DIR"

# Function to create symlink with backup
create_symlink() {
    local source_file="$1"
    local target_file="$2"
    local target_dir=$(dirname "$target_file")
    
    # Create target directory if it doesn't exist
    if [ ! -d "$target_dir" ]; then
        echo "Creating directory: $target_dir"
        mkdir -p "$target_dir"
    fi
    
    # Re-running setup should not archive the link it just created.
    # Match the stored target and the resolved path, so a relative link to
    # the same file is left alone too.
    if [ -L "$target_file" ]; then
        local linked resolved source_resolved
        linked=$(readlink "$target_file")
        resolved=$(readlink -f "$target_file" 2>/dev/null || true)
        source_resolved=$(readlink -f "$source_file" 2>/dev/null || true)
        if [ "$linked" = "$source_file" ] || { [ -n "$resolved" ] && [ "$resolved" = "$source_resolved" ]; }; then
            echo "Already linked: $target_file -> $source_file"
            return 0
        fi
    fi

    # Check if target already exists
    if [ -e "$target_file" ] || [ -L "$target_file" ]; then
        # Backup existing file/symlink
        local backup_file="$BACKUP_DIR/$(basename "$target_file").$TIMESTAMP"
        echo "Backing up existing $target_file to $backup_file"
        mv "$target_file" "$backup_file"
    fi
    
    # Create symlink
    echo "Creating symlink: $target_file -> $source_file"
    ln -s "$source_file" "$target_file"
}

# SaveZoneInformation=1 means Windows does not mark new files with a zone.
# 0x1 and 0x00000001 are the same DWORD as printed by reg.exe.
zone_identifier_is_disabled() {
    local key="$1" raw
    raw=$(reg.exe query "$key" /v SaveZoneInformation 2>/dev/null | tr -d '\r' | awk '/SaveZoneInformation/ { print $NF }') || true
    case "$raw" in
        0x1|0x00000001) return 0 ;;
        *) return 1 ;;
    esac
}

# The Policies key is writable by Administrators only. Ask Windows to elevate
# and write this user's hive by SID, so the prompt still updates the WSL user
# when the approved account is a different administrator.
elevate_zone_identifier() {
    local sid script encoded

    if ! command -v powershell.exe >/dev/null 2>&1; then
        echo "powershell.exe is not on PATH, so the policy was not set" >&2
        return 1
    fi
    sid=$(powershell.exe -NoProfile -Command "[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value" | tr -d '\r[:space:]')
    case "$sid" in
        S-1-*) ;;
        *)
            echo "Could not read the Windows user id, so the policy was not set" >&2
            return 1
            ;;
    esac

    script=$(cat <<EOF
\$regArgs = @(
  'add',
  'HKEY_USERS\\${sid}\\Software\\Microsoft\\Windows\\CurrentVersion\\Policies\\Attachments',
  '/v', 'SaveZoneInformation',
  '/t', 'REG_DWORD',
  '/d', '1',
  '/f'
)
try {
  \$proc = Start-Process -FilePath "\$env:SystemRoot\\System32\\reg.exe" -ArgumentList \$regArgs -Verb RunAs -Wait -PassThru
  if (\$null -eq \$proc.ExitCode) { exit 1 }
  exit \$proc.ExitCode
} catch {
  [Console]::Error.WriteLine(\$_.Exception.Message)
  exit 1
}
EOF
)
    encoded=$(printf '%s' "$script" | iconv -f utf-8 -t utf-16le | base64 | tr -d '\n')
    powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand "$encoded"
}

# Windows marks downloads with a Zone.Identifier stream. WSL shows that stream
# as its own file. The Attachment Manager policy stops new ones for this user.
# A second run sees the value already set and leaves the registry alone.
disable_zone_identifier() {
    local key output status

    if ! grep -qi microsoft /proc/version 2>/dev/null; then
        return 0
    fi
    if ! command -v reg.exe >/dev/null 2>&1; then
        echo "reg.exe is not on PATH, so Zone.Identifier was left enabled" >&2
        return 1
    fi

    key='HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Attachments'
    if zone_identifier_is_disabled "$key"; then
        echo "Zone.Identifier already disabled"
        return 0
    fi

    echo "Disabling Zone.Identifier marking for this Windows user"
    status=0
    output=$(reg.exe add "$key" /v SaveZoneInformation /t REG_DWORD /d 1 /f 2>&1) || status=$?
    output=$(printf '%s' "$output" | tr -d '\r')
    if [ "$status" -eq 0 ]; then
        return 0
    fi
    if ! printf '%s' "$output" | grep -qi 'Access is denied'; then
        printf '%s\n' "$output" >&2
        return 1
    fi

    echo "The policy key is read-only for this user. Approve the Windows administrator prompt."
    if ! elevate_zone_identifier; then
        return 1
    fi
    if zone_identifier_is_disabled "$key"; then
        echo "Zone.Identifier disabled"
        return 0
    fi
    echo "Zone.Identifier is still enabled." >&2
    return 1
}

# Create symlinks for configuration files
echo "Setting up dotfiles..."

# tmux configuration
create_symlink "$SCRIPT_DIR/tmux.conf" "$HOME/.tmux.conf"
create_symlink "$SCRIPT_DIR/bash/tmux-shell.sh" "$HOME/.tmux/tmux-shell.sh"
create_symlink "$SCRIPT_DIR/bash/tmux-session.sh" "$HOME/.tmux/tmux-session.sh"
create_symlink "$SCRIPT_DIR/tmux/filetree" "$HOME/.tmux/filetree"
create_symlink "$SCRIPT_DIR/tmux/ide" "$HOME/.tmux/ide"
# One source line so a new terminal tab can join tmux. The logic stays in the symlink.
tmux_session_marker='# tmux-session: .files'
tmux_session_line='[ -f "$HOME/.tmux/tmux-session.sh" ] && . "$HOME/.tmux/tmux-session.sh"'
if [ -f "$HOME/.bashrc" ] && grep -qF "$tmux_session_marker" "$HOME/.bashrc"; then
    echo "Already in .bashrc: tmux-session"
else
    # One blank line before the hook. Skip it when the file already ends on a blank line.
    if [ -s "$HOME/.bashrc" ] && [ -n "$(tail -n 1 "$HOME/.bashrc")" ]; then
        printf '\n' >> "$HOME/.bashrc"
    fi
    printf '%s\n%s\n' "$tmux_session_marker" "$tmux_session_line" >> "$HOME/.bashrc"
    echo "Added tmux-session hook to $HOME/.bashrc"
fi

# vim configuration
create_symlink "$SCRIPT_DIR/vim/vimrc" "$HOME/.vimrc"

# vim plugin settings (symlink entire folder)
create_symlink "$SCRIPT_DIR/vim/plugin_settings" "$HOME/.vim/plugin_settings"

# shellcheck source=bash/monitor-packages.sh
source "$SCRIPT_DIR/bash/monitor-packages.sh"
if ! monitor_install; then
    echo "Monitor install failed. Dotfiles are still linked." >&2
fi

if ! disable_zone_identifier; then
    echo "Zone.Identifier was not disabled. Dotfiles are still linked." >&2
fi

echo "Setup complete!"
echo "Backups are stored in: $BACKUP_DIR"
