# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Personal dotfiles for an Artix/Arch Linux desktop built around Niri and
Noctalia. Components:

- `niri/` — Niri scrollable tiling compositor config
- `noctalia/` — Noctalia user settings; `wallpapers/` (each PNG with its generator
  settings JSON) is seeded into `~/Pictures/Wallpapers` by the same component
- `pipewire/` — bass EQ for PipeWire/WirePlumber (`pipewire` component)
- `nvim/` — Neovim config (`init.lua`, Lazy.nvim plugin manager)
- `zsh/` — Zsh config (`.zshrc`, `aliases.zsh`, `prompt.zsh`)
- `ghostty/` — Ghostty terminal config, GTK CSS, and Noctalia theme
- `fastfetch/` — Fastfetch config and mini Arch logo; `wallfetch/` (palette from the
  wallpaper) is deployed by the same component
- `elx/` — elx file-listing config
- `xkb/` — custom XKB option `custom:reverse_tilde`, required by `niri/config.kdl`
- `yazi/`, `kitty/`, `chromium/`, `btop/`, `zed/`, `xdg/` — the `apps` component;
  btop, Zed and `mimeapps.list` are seeded copies, not symlinks
- `systemd/` — ssh-agent plus personal user services (`services` component, Arch only)
- `pacman/packages-*.txt` — remaining Arch/AUR packages not managed by `install.sh`
- `tutors` component — builds rozeraf/tutors from source, no config files
- `tests/install_test.sh` — installer tests, run against a temporary `$HOME`
- `zen/` — Zen Browser `user.js` and chrome CSS (not linked by `install.sh`); see `zen/README.md`

## Build & Install

### Neovim

Plugins install automatically via Lazy.nvim on first launch. The configuration
targets Neovim 0.12 or newer.

## Architecture Notes

### Neovim (`nvim/`)

`init.lua` is a small entry point. Core options, keymaps, highlights, and the
VS Code compatibility spec live in `lua/config/`; each plugin group lives in a
separate `lua/plugins/` module loaded through Lazy's `import` mechanism.

The setup is deliberately a lightweight editor, not an IDE. Do not add LSP,
Mason, Treesitter plugins, project-wide search, Git frontends, or file-tree
sidebars unless explicitly requested.

Key behavior: normal `d`, `y`, `x`, and `p` operations use the system clipboard.
Other operators, including `c` and `s`, retain normal Vim register behavior.

### zsh

`.zshrc` sources `aliases.zsh` and `prompt.zsh` from the
directory its symlink resolves to. File-listing aliases use `elx`; the shell
also initializes fzf-tab, zoxide, autosuggestions, syntax highlighting, and
history substring search.

Startup speed is a requirement: no external processes on the hot path. Tool
init scripts (`fzf --zsh`, `zoxide init`) are cached in `~/.cache/zsh`, and
`prompt.zsh` is a native prompt (no Starship) whose `git status` runs
asynchronously.

## Scripts

- `zen/scripts/zen-test.py` — isolated Zen over Marionette: `ctrltab` screenshots/measures the Ctrl+Tab panel, `js` runs chrome JS
- `zen/scripts/install-autoconfig.sh` — installs the Zen Ctrl+Tab JS patch into /opt plus a pacman hook (sudo)

## Dependencies

```zsh
sudo pacman -S base-devel neovim git ripgrep fd fzf bat zoxide \
  fastfetch ghostty ttf-nerd-fonts-symbols-common wl-clipboard
```
