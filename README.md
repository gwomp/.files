# IDE setup (`.files`)

This repo is the canonical **Vim + tmux** config for a terminal IDE on WSL2. Theme is Tomorrow Night 80s. Prefix is stock tmux **`Ctrl-b`**. There are no tmux plugins. Vim only uses vim-plug plus the four plugins listed below.

Companion scripts (not in this git repo) live under `~/.tmux/filetree/` and `~/.tmux/ide/`. `tmux.conf` calls them by absolute path.

## Layout of a window

Each tmux window is one “workspace”:

```
┌─ files (path) ─┬─ vim / shell title ──────────────┐
│ ↑ ▾ ◀ /      │                                   │
│ ────────       │         editor or shell           │
│ Active         │                                   │
│ folders/files  ├───────────────────────────────────┤
│                │  extra split (optional)           │
├─ keys ─────────┤                                   │
└────────────────┴───────────────────────────────────┘
  session | 1:win 2:win               date  clock
```

- **Left:** file tree. Path is in the unclickable top border. Toolbar: **`↑`** **`▾`** **`◀`** then **`/`** filter. Click+drag the splitter to resize.
- **Under the tree:** a keys pane. It follows whatever is focused (tree, vim, shell, copy-mode, Cursor agent).
- **Right:** the main pane (shell or vim). The header shows the title and git branch. Extra splits stay in this column.
- **Bottom:** tmux windows (the real tmux tabs), date, clock.

Vim has its **own tabline** (filename only). The tree’s **Active** list is the same set of files.

## What lives where

| Path | Role |
|------|------|
| `~/.files/tmux.conf` | Canonical tmux config (symlinked to `~/.tmux.conf`) |
| `~/.files/bash/tmux-shell.sh` | Pane shell startup (symlinked to `~/.tmux/tmux-shell.sh`) |
| `~/.files/bash/tmux-session.sh` | New WSL tab joins session `main` (symlinked to `~/.tmux/tmux-session.sh`) |
| `~/.files/vim/vimrc` | Canonical vimrc (symlinked to `~/.vimrc`) |
| `~/.files/vim/plugin_settings/` | NERDTree + tmux Active-sync (symlinked to `~/.vim/plugin_settings`) |
| `~/.tmux/filetree/` | Sidebar tree, open-in-vim, Active list store |
| `~/.tmux/ide/` | Git branch on the pane header, copy-to-Windows, scratch popup, keys pane, menus |

`setup.sh` links those `.files` targets into `$HOME`. The `~/.tmux/filetree` and `~/.tmux/ide` scripts must already be on the machine.

## Requirements

- WSL2, bash, **tmux 3.4**
- Vim 8.1+ (this box runs 9.1)
- `git`, `curl` (vim-plug bootstrap)
- Optional: `rg` (ripgrep) for `:grep`; `glow` for markdown preview; `clip.exe` (WSL) for clipboard

No Python. No extra tmux plugins (TPM is not loaded).

## Install

```bash
cd ~/.files
./setup.sh
```

That backs up any existing `~/.tmux.conf`, `~/.vimrc`, and `~/.vim/plugin_settings` into `~/.files/.backups/`, then symlinks:

- `~/.tmux.conf` → `~/.files/tmux.conf`
- `~/.vimrc` → `~/.files/vim/vimrc`
- `~/.vim/plugin_settings` → `~/.files/vim/plugin_settings`

First Vim start installs vim-plug (if missing) and the plugins. Reload tmux:

```bash
tmux source-file ~/.tmux.conf
```

or inside tmux: **`Ctrl-b r`**.

### Teardown

```bash
cd ~/.files
./teardown.sh
```

Removes those three symlinks and restores the newest backup for each, if one exists.

## Design constraints

- **tmux windows** are the session tabs (status bar). A pane cannot have native tmux tabs.
- **Open files** are vim tabs (`:tab drop`). The sidebar Active section is an index into that list, stored per tmux window as `@filetree-tabs`.
- File chips do **not** go on the status bar (tmux 3.4 mouse ranges cannot style a name+close chip cleanly).
- NERDTree (`Ctrl-n`) stays inside vim. It does not replace the tmux tree.

## Theme

Tomorrow Night Eighties everywhere: vim colorscheme, tmux status/borders, tree colors.

Truecolor: `default-terminal tmux-256color`, `terminal-overrides *:Tc`, vim `termguicolors`.

Pane headers are a filled bar (`fill` in `pane-border-format`). `pane-border-lines heavy` draws UTF-8 pipes and tees, including the vertical splitters.

| Role | Color |
|------|--------|
| Status bar | `#393939` |
| Session name | `#99cc99` pill (orange `#f99157` pill while prefix is held) |
| Current window, clock | `#f99157` |
| Keys header | orange text on `#393939` idle, `#f99157` fill when selected |
| Date | `#cc99cc` |
| File tree header | purple text on `#393939` idle, `#cc99cc` fill when selected |
| Content pane header | `#66cccc` idle, `#f99157` when selected |
| Dirty git branch | `#f2777a` chip on the selected content header |
| Pane borders | `#66cccc`, `#f99157` on the selected pane |
| Idle window titles | `#999999` |
| TUI directories and key chords | `#6699cc` |
| Background | `#2d2d2d` |

## Tmux

Prefix: **`Ctrl-b`**. Session name on the left turns orange while prefix is held. Reload: **`Ctrl-b r`**.

A new Windows Terminal tab runs `~/.tmux/tmux-session.sh` from `~/.bashrc` and `exec`s `tmux new-session -A -s main`, so every tab is the same session. Inside tmux the line does nothing. `TMUX_SKIP=1` skips it for a raw shell. Panes then start through `tmux-shell.sh`: an aqua `❯`, or a red exit code and a red command name on the title after a failure.

### Windows

- Numbered from 1, renumbered on close.
- Automatic name: directory basename if the pane is a shell, else the command (`vim` stays `vim`).
- Click a window to select, drag to reorder. Right-click the window name to rename.
- `monitor-activity` is on and `visual-activity` is off. Activity and last-window styles match idle tabs, because idle windows often already have `window_activity_flag` set. A bell in another window turns that tab red.
- A dirty repo adds a red `*` on an idle window tab (dark `*` on the orange current tab).
- **`Ctrl-b f`** find-window.
- **`Ctrl-b L`** last window (`prefix l` is pane-right, not last-window).
- **`Ctrl-b c`** new window in the current pane’s directory.

New windows get a file tree automatically.

### Panes

| Key | Action |
|-----|--------|
| `Ctrl-b h/j/k/l` | Move focus (repeatable). Also `Ctrl-b Ctrl-h/j/k/l` |
| `Ctrl-b "` | Split down, same directory |
| `Ctrl-b %` | Split right, same directory |
| `Ctrl-b z` | Zoom |
| `Ctrl-b g` | Scratch shell popup (80%×70%, current directory) |
| `Ctrl-b G` | Git status and recent commits for this pane |
| Right-click pane | Stock tmux menu plus **Move Left / Move Right** (spatial, not `swap-pane -U/-D`) |

Click a pane to focus. Drag a **border** to resize. Drag inside a pane starts copy-mode selection unless the program eats the mouse (vim does).

Killing the last non-tree pane closes the window (`pane-exited` → `maybe-close.sh`).

### Copy mode

`Ctrl-b [` enters copy-mode (vi keys).

| Key | Action |
|-----|--------|
| `v` / `V` / `Ctrl-v` | Character / line / block select |
| `y` or Enter or mouse-drag end | Copy to tmux buffer **and** `clip.exe` |
| `Ctrl-b ]` | Paste |
| `/` `?` | Search |
| `q` | Quit |

### Status bar

Left: session name. Middle: window list. Right: date and clock (`status-interval 1`).

The git branch is on the content pane header, not the bottom status bar. `~/.tmux/ide/git-status.sh` writes pane option `@ide-git` from that pane's directory (plain text, cached ~3s per directory; a trailing `*` means dirty). The branch used to stop at 24 characters. It now keeps as many characters as the title has left after the command and folder, and ends with `…` when it does not fit. Resize refreshes that cut. A window-level value is removed so panes in different folders do not share one branch. `pane-border-format` appends it in the header colour. On the selected pane, a trailing `*` draws that word with a `#f2777a` background and dark text. It does not set `fill`, because that colour paints the whole title bar and would stay put when focus moves. Other panes keep the branch in the idle aqua bar. The script does **not** print to stdout (that used to dump `#[fg=…]branch` into a pane on window switch). Refresh is on config load, `after-select-window`, `after-select-pane`, `after-resize-pane`, and when a new pane's shell `cd`s. That shell is `bash --rcfile ~/.tmux/tmux-shell.sh`, which sources `~/.bashrc` and then starts the git update outside bash job control so `cd` does not print `Done`.

## File tree (tmux sidebar)

Toggle collapse: click **`◀`** on the **toolbar**, or **`Ctrl-b Tab`**, or `q` in the tree. The tree never fully closes; it shrinks to a magenta **`▶`** rail. Click the rail or **`Ctrl-b Tab`** again to expand. **`Ctrl-b Backspace`** expands (if needed) and focuses the tree.

Dragging the splitter shut also collapses (keys pane hides). Dragging it wide again restores the tree and keys.

The tree is a bash TUI in a pane (`browse.sh`): alt screen, SGR mouse. Path stays in the unclickable pane-border header. Row 1 is a **toolbar** on the left (away from the split, which tmux 3.4 treats as resize): **`↑`** up, **`▾`/`▸`** expand or collapse all folders, **`◀`** collapse the sidebar. Then a **`/`** filter field (click or press `/`; Esc clears). A grey `────` hairline is row 2 (no scrollbar on those rows). Overlay scrollbar is on the list below, in the last interior column (the true last cell stays empty so tmux’s border pipes do not flicker). Click or drag the magenta thumb — or the empty cell against the split — to scroll.

### Keys in the tree

| Key | Action |
|-----|--------|
| `j` `k` | Move |
| `h` `l` | Collapse / expand folder (or Active header) |
| Enter | File: open in vim. Folder: `cd` the main shell |
| Click | Select. Toolbar **`↑`** up, **`/`** filter, **`▾`/`▸`** expand/collapse all folders, **`◀`** rail. Drag the magenta bar (list rows only) to scroll. Folders still toggle. Active files open. Directory files do **not** open on click |
| `/` | Filter |
| `.` | Hidden files |
| `g` `G` | Top / bottom |
| `,` or right-click | Context menu (open, copy path, rename, delete, new file/folder, new window, …) |
| `c` | `cd` main pane to the selected folder |

Header crumbs show the path; they are not clickable (tmux 3.4 only offers mouse on the right/bottom of a pane border). Use the toolbar **`↑`** to go up.

### Active section

The **toolbar** is sticky on row 1, with a hairline under it. Active files appear under that when this window has an editor open. The scrollbar starts on the list, not the chrome:

```
↑ ▾ ◀ /
────────────────────────────────
▾ Active
    foo.js
    bar.php
 ────────
▸ src/
```

- Default **expanded**. `h`/`l` or click the header to fold.
- Enter or click a child: focus the editor pane and `:tab drop` that path.
- Not filtered by the tree’s cwd; files stay listed if you `cd` elsewhere.

The list is window option `@filetree-tabs` (`tabs.sh`). Sources of truth:

1. Opening from the tree (`open.sh` → `tabs.sh add`, then vim `:tab drop`).
2. Vim sync (`plugin_settings/filetree-active.vim`): tabline names are basenames; Buf/Tab events push the current vim tabs into `@filetree-tabs`. NERDTree `:edit` in the same tab **replaces** that tab’s entry.
3. `VimLeave` clears the list (blocking `system()`, because `job_start` dies with the pane).
4. If vim is gone and the pane closed, the tree notices within about a second and drops Active.

Closing a tab inside vim updates Active on the next sync. First cut used to go stale; the vim autocmd is what keeps it honest.

### Opening files

`open.sh` never types into a random shell.

- No editor yet: split vim above the main pane (~70% height) on that file.
- Vim already running: send `:execute 'tab drop' fnameescape('…')` (reuse the tab if that file is open).
- Marks the editor pane with `@filetree-is-editor` so later opens hit the same pane.

## Vim

Leader is **Space**.

### Plugins (vim-plug)

| Plugin | Why |
|--------|-----|
| `preservim/nerdtree` | In-vim explorer (`Ctrl-n`) |
| `tpope/vim-fugitive` | `:Git`, statusline branch |
| `tpope/vim-commentary` | `gc` comments |
| `chriskempson/tomorrow-theme` | Tomorrow Night Eighties (`rtp`: `vim`) |

Stock pack: `matchit` (`%` on `if/endif` and tags). Netrw is disabled so it does not fight NERDTree.

### Maps

| Key | Action |
|-----|--------|
| `Space h` | Clear search highlight |
| `Space f` | `:find` (uses `path+=**`; ignores `node_modules`, `.git`, `dist`, `vendor`) |
| `Space /` | `:grep` (ripgrep `--vimgrep` if `rg` is on `PATH`) |
| `Space q` | Open quickfix |
| `]q` `[q` | Next / previous quickfix |
| `Space gs` | `:Git` |
| `Space gd` | `:Gdiffsplit` |
| `Space n` | Toggle relative/absolute numbers |
| `Space r` | Reveal the current file in the tmux tree |
| `Space ev` / `Space sv` | Edit / source vimrc |
| `Space mp` | Markdown: `glow %` (needs `glow`) |
| `Ctrl-n` | NERDTree toggle |
| `gt` `gT` | Next / previous vim tab |
| `Ctrl-w h/j/k/l` | Vim splits |
| Arrow+Ctrl | Resize vim splits |

Insert: naive auto-pairs for `(`/`[`/`{`/`'`.

### Editor behavior

- `filetype plugin indent on`, 4-space expandtab (ftplugins can override).
- `termguicolors`, `showtabline=2`, custom tabline = **basename** only (`+` if modified). NERDTree windows do not steal the label.
- `autoread` + `checktime` on focus / `BufEnter` / `CursorHold` (tmux `focus-events` is on).
- `ttimeoutlen=50` so Esc is not slow against tmux `escape-time 10`.
- Persistent undo in `~/.vim/undodir`. No swap/backup files. `hidden` on.
- `signcolumn=auto` (empty gutter until something uses signs).
- WSL: `TextYankPost` also pipes unnamed yanks to `clip.exe`.

### NERDTree vs tmux tree

tmux tree is the session explorer (open files, `cd` the shell, Active list). NERDTree is optional inside vim. It stays on the left of the **vim** window; TabEnter only moves the NERDTree window, never `wincmd H` on the file (that swap was a bug). Vim with no args still opens NERDTree on start.

## Keys pane

`hotkey-pane.sh` under the tree. Re-reads the focused pane and swaps the cheat sheet (tree / vim / shell / copy / Cursor). Scroll with wheel or `j` `k`.

## Scripts (runtime)

### `~/.tmux/filetree/`

| Script | Job |
|--------|-----|
| `toggle.sh` | Collapse/expand the tree rail (never kills the pane) |
| `ensure.sh` / `ensure-all.sh` | Tree on new/existing windows |
| `ensure-hotkeys.sh` | Keys split under the tree |
| `browse.sh` | The tree TUI |
| `open.sh` | Spawn or `:tab drop` in the editor |
| `tabs.sh` | `@filetree-tabs` store (`add`, `sync`, no status-bar paint) |
| `maybe-close.sh` | Close a window that is only sidebar leftovers |
| `pane-move.sh` | Spatial move left/right for the pane menu |

### `~/.tmux/ide/`

| Script | Job |
|--------|-----|
| `git-status.sh` | Per-pane branch + dirty → pane `@ide-git` (stdout discarded) |
| `copy-clip.sh` | tmux buffer + Windows clipboard |
| `scratch.sh` | Popup shell |
| `hotkey-pane.sh` / `hotkeys.sh` | Cheat sheet |
| `menu.sh` | Shared overlay menu (tree context menu) |

## Reloading after edits

| What you changed | How to pick it up |
|------------------|-------------------|
| `tmux.conf` | `Ctrl-b r` or `tmux source-file ~/.tmux.conf` |
| `browse.sh` / tree scripts | Respawn the tree pane (toggle off/on, or `respawn-pane` on the `@filetree` pane) |
| `hotkeys.sh` | Respawn the keys pane |
| `vimrc` / `plugin_settings` | `:source $MYVIMRC` or restart vim |

Hardcoded paths in `tmux.conf` and the scripts are `/home/cungaro/...`. If this config moves to another user, those strings have to change.
