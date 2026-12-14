#!/bin/bash

# Setup script for dotfiles
# Creates symlinks to configuration files, backing up existing files first.
# Also installs wsltop.exe on WSL, or htop on Linux.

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
    if [ -L "$target_file" ] && [ "$(readlink "$target_file")" = "$source_file" ]; then
        echo "Already linked: $target_file -> $source_file"
        return 0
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

# Create symlinks for configuration files
echo "Setting up dotfiles..."

# tmux configuration
create_symlink "$SCRIPT_DIR/tmux.conf" "$HOME/.tmux.conf"
create_symlink "$SCRIPT_DIR/bash/tmux-shell.sh" "$HOME/.tmux/tmux-shell.sh"
create_symlink "$SCRIPT_DIR/bash/tmux-session.sh" "$HOME/.tmux/tmux-session.sh"
# One source line so a new terminal tab can join tmux. The logic stays in the symlink.
tmux_session_marker='# tmux-session: .files'
tmux_session_line='[ -f "$HOME/.tmux/tmux-session.sh" ] && . "$HOME/.tmux/tmux-session.sh"'
if ! grep -qF "$tmux_session_marker" "$HOME/.bashrc"; then
    # One blank line before the hook. Skip it when the file already ends on a blank line.
    if [ -s "$HOME/.bashrc" ] && [ -n "$(tail -n 1 "$HOME/.bashrc")" ]; then
        printf '\n' >> "$HOME/.bashrc"
    fi
    printf '%s\n%s\n' "$tmux_session_marker" "$tmux_session_line" >> "$HOME/.bashrc"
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

echo "Setup complete!"
echo "Backups are stored in: $BACKUP_DIR"
