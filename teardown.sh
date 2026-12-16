#!/bin/bash

# Teardown script for dotfiles
# Removes symlinks, restores a real previous file, and uninstalls the host monitor.

set -e  # Exit on error

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$SCRIPT_DIR/.backups"

# True when a backup is a symlink into this repo. Those are previous setup
# runs, not a config that existed before setup.
points_at_repo() {
    local path="$1"
    local raw canon

    [ -L "$path" ] || return 1
    raw=$(readlink "$path")
    case "$raw" in
        "$SCRIPT_DIR"|"$SCRIPT_DIR"/*) return 0 ;;
    esac
    canon=$(readlink -f "$path" 2>/dev/null || true)
    case "$canon" in
        "$SCRIPT_DIR"|"$SCRIPT_DIR"/*) return 0 ;;
    esac
    return 1
}

# Function to remove symlink and restore backup
remove_symlink() {
    local target_file="$1"
    local base candidate latest

    # Check if target is a symlink
    if [ -L "$target_file" ]; then
        echo "Removing symlink: $target_file"
        rm "$target_file"
    elif [ -e "$target_file" ]; then
        echo "Warning: $target_file exists but is not a symlink. Skipping."
        return 0
    else
        echo "No symlink found at $target_file"
        return 0
    fi

    base=$(basename "$target_file")
    latest=""
    if [ -d "$BACKUP_DIR" ]; then
        while IFS= read -r -d '' candidate; do
            if points_at_repo "$candidate"; then
                echo "Dropping backup that points at this repo: $candidate"
                rm "$candidate"
                continue
            fi
            if [ -z "$latest" ] || [ "$candidate" -nt "$latest" ]; then
                latest=$candidate
            fi
        done < <(find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -name "$base.*" -print0)
    fi

    # A directory (or a symlink to one) is a valid backup. -f used to skip those.
    if [ -n "$latest" ]; then
        echo "Restoring backup: $latest -> $target_file"
        mv "$latest" "$target_file"
    else
        echo "No backup found for $target_file"
    fi
}

# Remove symlinks and restore backups
echo "Tearing down dotfiles..."

# Remove tmux configuration symlink
remove_symlink "$HOME/.tmux.conf"
remove_symlink "$HOME/.tmux/tmux-shell.sh"
remove_symlink "$HOME/.tmux/tmux-session.sh"
remove_symlink "$HOME/.tmux/filetree"
remove_symlink "$HOME/.tmux/ide"
if [ -f "$HOME/.bashrc" ]; then
    sed -i '/# tmux-session: \.files/d;/\.tmux\/tmux-session\.sh/d' "$HOME/.bashrc"
fi

# Remove vim configuration symlink
remove_symlink "$HOME/.vimrc"

# Remove vim plugin settings symlink (entire folder)
remove_symlink "$HOME/.vim/plugin_settings"

# shellcheck source=bash/monitor-packages.sh
source "$SCRIPT_DIR/bash/monitor-packages.sh"
if ! monitor_uninstall; then
    echo "Monitor uninstall failed. Symlinks are still removed." >&2
fi

echo "Teardown complete!"
