# dotfiles

Personal configuration for an Artix/Arch Linux desktop built around Niri and Noctalia Shell.

## Current stack

- **OS:** Artix Linux (Arch-compatible packages)
- **Compositor:** Niri
- **Desktop shell:** Noctalia Shell
- **Shell:** Zsh with a native async prompt
- **Terminal:** Ghostty
- **Editor:** Neovim
- **CLI tools:** `elx`, `fzf`, `ripgrep`, `fd`, `bat`, `zoxide`

## Repository layout

```text
dotfiles/
├── install.sh    Interactive Arch/Artix bootstrap and linker
├── btop/         btop config (seeded copy)
├── chromium/     Chromium flags (tlsfrag PAC proxy)
├── fastfetch/    Fastfetch config
├── ghostty/      Ghostty terminal config, GTK styling, and generated theme
├── kitty/        Kitty terminal config
├── niri/         Niri compositor and Noctalia integration
├── noctalia/     Noctalia user settings
├── nvim/         Neovim config managed with lazy.nvim
├── pacman/       Managed repository blocks, Artix protection hook, package lists
├── pipewire/      PipeWire and WirePlumber bass EQ settings
├── systemd/      systemd user units used on Arch (ssh-agent, personal services)
├── wallfetch/    Independent palette provider config and template
├── tests/        Isolated installer tests
├── wallpapers/   Wallpapers copied into ~/Pictures/Wallpapers (never overwritten)
├── xdg/          Default applications (mimeapps.list, seeded copy)
├── xkb/          Custom XKB option custom:reverse_tilde used by Niri
├── yazi/         Yazi keymap and Noctalia flavor
├── zed/          Zed settings (seeded copy)
├── zen/          Zen Browser user.js, chrome CSS, test script (see zen/README.md)
├── zsh/          Zsh startup, aliases, and functions
└── elx/          elx file-listing config
```

These remain opinionated personal settings. Review display, wallpaper, and
application-specific values before deploying them to a different machine.

## Installation

The interactive installer supports both Arch Linux and Artix Linux. It asks
which platform and components to install and whether Pacman should use the
additional repositories. It shows package commands before running them, backs
up conflicting files, and creates relative symbolic links.

```bash
git clone https://github.com/rozeraf/dotfiles.git ~/projects/dotfiles
cd ~/projects/dotfiles
./install.sh
```

The recommended repository mode adds `[raf]` before `[extra]`. On Artix it also
installs `artix-archlinux-support`, enables Arch's mirror list, and installs a
pre-transaction hook that refuses Arch `systemd` packages. Noctalia is then
installed from `[extra]`; `elx`, `wallfetch`, and `desktop-stack` come from
the signed `[raf]` repository. The installer asks before downloading its public
key, verifies fingerprint `8180ACCD03D345F7681D2D37DDCE5997AEB9743D`, and
locally signs it with `pacman-key`. Existing unrelated Pacman settings and
repository blocks are kept, and the old `/etc/pacman.conf` is backed up before
replacement.

On Artix, the installer replaces the package-provided Arch mirror list with a
small ordered set of HTTPS mirrors so Pacman can fail over when one endpoint is
slow. Failed package transactions are refreshed and retried once; completed
downloads remain in Pacman's cache.

If repository setup is declined, `/etc/pacman.conf` is left untouched. The
installer retains the fallback plan: on Artix it installs `noctalia-git` with
`paru` and builds the personal Rust tools from their source repositories. If
`paru` is missing, it is bootstrapped from its AUR PKGBUILD after installing
`base-devel` and Git.

The full setup includes Niri, Noctalia, Ghostty, Neovim, Zsh,
PipeWire, Fastfetch, fonts and Wayland utilities. It can also clone, build, and install
`fzf-tab` and the three programs from
[`rozeraf/tutors`](https://github.com/rozeraf/tutors). User-built binaries are
installed into `~/.local/bin`. The three personal tools are built this way only
in fallback mode; repository mode installs their packages into `/usr/bin`.

On Arch the `niri` component also installs `ly` and offers to enable
`ly@tty2.service` when no display manager is configured yet, and the `zsh`
component links `systemd/ssh-agent.service` into `~/.config/systemd/user` and
enables it, so `SSH_AUTH_SOCK` points at `$XDG_RUNTIME_DIR/ssh-agent.sock` just
like the Dinit service on Artix. Neovim formatters (`stylua`, `black`,
`prettier`, `clang-format`) are installed from the official repositories.

The `niri` component also links `xkb/` into `~/.config/xkb`. It defines the
`custom:reverse_tilde` option used by the keyboard block in `niri/config.kdl`
(`` ` `` and `~` swapped on the US layout, `ё` kept on the Russian one).

The `apps` component links the Yazi, Kitty and Chromium configs. Btop, Zed and
`mimeapps.list` are rewritten by their applications with an atomic rename,
which would replace a symlink, so they are copied only when missing and are
never overwritten afterwards.

The `services` component (Arch only) links the personal user units
`nexus-backend`, `nexus-bot` and `tlsfrag` into `~/.config/systemd/user`. Each
unit is enabled only when its binary has already been built
(`~/projects/nexus-watch-rs/target/release/*`, `~/.local/bin/tlsfrag`);
otherwise the installer prints the command to enable it later. On Artix the
projects ship their own Dinit service files.

The `noctalia` component also installs the `raf/global-menu` plugin from the
private `rozeraf/noctalia-appmenu` repository (its daemon is built with Cargo
and needs `libdbusmenu-glib`). Log in with `gh auth login` before running the
installer, otherwise this step is skipped with a warning and can be repeated
later with `./install.sh --components noctalia`.

Useful modes:

```bash
./install.sh --dry-run
./install.sh --platform artix --yes
./install.sh --platform artix --with-repositories --dry-run
./install.sh --platform artix --without-repositories
./install.sh --components nvim,zsh --no-packages
./install.sh --components fastfetch,elx,tutors
```

### Updating

Pull this repository and run the installer again. Correct links are left
untouched; source-built projects are updated with a fast-forward-only pull.

```bash
git pull --ff-only
./install.sh
```

### Backups and recovery

The installer never silently overwrites an existing path. Conflicts are moved
to a timestamped directory under `~/.local/state/dotfiles-backups/`, and that
directory is printed in the final summary. To recover a file, remove its new
symlink and move the corresponding backup back into place.

### Uninstalling links

Uninstall mode removes symlinks that still point to their managed sources. It
also removes the seeded Noctalia config directory only while it still matches
the repository defaults; a user-modified copy is preserved. It does not remove
packages, source repositories, Pacman repository configuration or hooks, user
data, or unrelated files.

```bash
./install.sh --uninstall --components all --yes
```

Run `./install.sh --help` for all options.

## Noctalia

The installer copies the repository defaults into the editable
`~/.config/noctalia` directory. It then creates
`~/.local/state/noctalia → ~/.config/noctalia`, so Noctalia's state-backed
settings can be managed from the conventional config directory without tying
the live files to the dotfiles checkout.

## PipeWire

The `pipewire` component installs PipeWire, its PulseAudio and ALSA
compatibility layers, and WirePlumber. The conflict-prone JACK replacement is
left optional. Its active WirePlumber drop-in applies an embedded parametric
bass EQ and preamp to the MCHOSE V9 Pro USB output; `pipewire/bass-eq.txt`
documents the preset without introducing a home-directory-dependent path. The
older standalone PipeWire EQ module is retained as `bass-eq.conf.disabled` for
reference and is not loaded. The installer enables the user services through
Dinit on Artix or systemd on Arch and starts them after deploying the configs.
On Artix it installs the dedicated `pipewire-dinit`, `pipewire-pulse-dinit`,
and `wireplumber-dinit` service packages first.

## Fastfetch

The Fastfetch config depends on two small external utilities:

- [`desktop-stack`](https://github.com/rozeraf/desktop-stack) detects the active compositor, desktop shell, bar, and related services.
- [`wallfetch`](https://github.com/rozeraf/wallfetch) independently extracts an ordered wallpaper palette; Fastfetch consumes its formatted template output.

Install both before using `fastfetch/config.jsonc`:

```bash
git clone https://github.com/rozeraf/desktop-stack.git ~/projects/desktop-stack
cargo build --release --manifest-path ~/projects/desktop-stack/Cargo.toml
install -Dm755 ~/projects/desktop-stack/target/release/desktop-stack ~/.local/bin/desktop-stack

git clone https://github.com/rozeraf/wallfetch.git ~/projects/wallfetch
make -C ~/projects/wallfetch PREFIX="$HOME/.local" install
```

Then link or copy the consumer config and the independent wallfetch config:

```bash
mkdir -p ~/.config/fastfetch
ln -sfn "$PWD/fastfetch/config.jsonc" ~/.config/fastfetch/config.jsonc
mkdir -p ~/.config/wallfetch
ln -sfn "$PWD/wallfetch/config.toml" ~/.config/wallfetch/config.toml
ln -sfn "$PWD/wallfetch/template" ~/.config/wallfetch/template
```

The config intentionally remains strict JSON despite the `.jsonc` extension. Noctalia's Fastfetch community template merges generated UI colors with `jq`, so comments and trailing commas would break theme updates. Dependency links therefore live here rather than as comments in the config.

Fastfetch calls both tools through command modules:

```text
wallpaper → wallfetch colors → reusable palette
                              └── template → wallfetch render → Fastfetch
desktop session → desktop-stack → Fastfetch
```

Noctalia may continue updating title, key, and percentage colors. The rendered template bypasses that generated palette and comes from the independent `wallfetch` pipeline. Both commands are resolved through `PATH`, so packages installed in `/usr/bin` and local builds installed in `~/.local/bin` work without config changes.

## Shell

The Zsh configuration does not use Oh My Zsh. It loads system packages directly:

- zsh-autosuggestions;
- zsh-history-substring-search;
- zsh-syntax-highlighting;
- fzf and fzf-tab;
- zoxide.

Selecting the `zsh` installer component deploys the shell config (with the
native prompt in `zsh/prompt.zsh`) and clones `fzf-tab` into `~/.local/share/zsh/fzf-tab`. This core shell
setup is installed even with `--no-extras`.

Notable aliases:

```text
ff       fastfetch
ls       elx
la       elx -la
ll       elx -l
tree     elx --tree
zi       interactive zoxide jump (from zoxide init)
```

## Neovim

Neovim is configured as a lightweight editor for quick changes rather than a
second IDE. Plugins are managed by
[lazy.nvim](https://github.com/folke/lazy.nvim) and split into small modules.
The setup keeps Oil, simple buffer/path completion, formatting, sessions,
ToggleTerm, Alpha, Which-key, Noice, Catppuccin, and a compact set of editing
helpers. It intentionally has no LSP, Mason, Treesitter plugin, project search,
Git integration, or file-tree sidebar.

Main mappings use `Space` as leader:

```text
-             open Oil
<leader>a     open Alpha dashboard
<leader>bd    close buffer
<leader>1..9  switch buffer
<leader>tf    floating terminal
d/y/x/p       use the system clipboard
```

## Tutors

The interactive terminal cheatsheets previously stored here now live in the
separate [`rozeraf/tutors`](https://github.com/rozeraf/tutors) repository.

## Full package set

`pacman/packages-arch.txt` and `pacman/packages-aur.txt` list the remaining
packages of the desktop that the installer does not manage: base system and
boot, network, applications, and development tools. Artix-only packages are
left out. Install them on Arch after `install.sh`:

```bash
sudo pacman -S --needed - < <(grep -v '^#' pacman/packages-arch.txt | grep .)
paru -S --needed - < <(grep -v '^#' pacman/packages-aur.txt | grep .)
```

## Base dependencies

Typical packages for this setup:

```bash
sudo pacman -S --needed base-devel git neovim zsh fastfetch \
  ripgrep fd fzf bat zoxide wl-clipboard ghostty \
  zsh-autosuggestions zsh-history-substring-search zsh-syntax-highlighting \
  ttf-nerd-fonts-symbols-common
```

Niri, Noctalia, `elx`, AUR helpers, language servers, and optional development tools are intentionally installed separately.
