#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
ALL_COMPONENTS=(niri noctalia pipewire ghostty nvim zsh starship fastfetch elx apps services tutors)

PLATFORM=""
DRY_RUN=false
ASSUME_YES=false
INSTALL_PACKAGES=true
INSTALL_EXTRAS=true
UNINSTALL=false
COMPONENTS_ARG=""
REPOSITORY_MODE=ask
USE_ADDITIONAL_REPOS=false
PACKAGE_SETUP_READY=false
BACKUP_DIR="${HOME}/.local/state/dotfiles-backups/$(date +%Y%m%d-%H%M%S-%N)"
BACKUP_USED=false

declare -A SELECTED=()
declare -a INSTALLED=()
declare -a SKIPPED=()
declare -a BACKED_UP=()

usage() {
	cat <<'EOF'
Usage: ./install.sh [options]

Interactive installer for this Artix/Arch Linux desktop setup.

Options:
  --platform arch|artix      Select the package source explicitly
  --components LIST         Comma-separated components or "all"
  --no-packages             Only deploy configuration files
  --no-extras               Skip source builds and third-party tools
  --with-repositories       Configure raf and protected Arch repositories
  --without-repositories    Keep Pacman configuration unchanged
  --dry-run                 Print actions without changing the system
  --yes, -y                 Accept defaults and confirmations
  --uninstall               Remove managed links and unchanged seeded configs
  --help, -h                Show this help

Components:
  niri noctalia pipewire ghostty nvim zsh starship fastfetch elx apps services tutors

Examples:
  ./install.sh
  ./install.sh --platform artix --yes
  ./install.sh --components nvim,zsh,starship --no-packages
  ./install.sh --dry-run --components all
  ./install.sh --uninstall --components nvim,zsh
EOF
}

log() {
	printf '\033[1;34m==>\033[0m %s\n' "$*"
}

warn() {
	printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2
}

die() {
	printf '\033[1;31merror:\033[0m %s\n' "$*" >&2
	exit 1
}

print_command() {
	printf '  '
	printf '%q ' "$@"
	printf '\n'
}

run() {
	print_command "$@"
	if ! $DRY_RUN; then
		"$@"
	fi
}

run_optional() {
	print_command "$@"
	if ! $DRY_RUN && ! "$@"; then
		warn "command failed; setup will take effect on the next login: $*"
	fi
}

confirm() {
	local prompt=$1
	if $ASSUME_YES; then
		return 0
	fi
	local answer
	read -r -p "$prompt [y/N] " answer || answer=""
	[[ $answer == [yY] || $answer == [yY][eE][sS] ]]
}

contains_component() {
	local wanted=$1 component
	for component in "${ALL_COMPONENTS[@]}"; do
		[[ $component == "$wanted" ]] && return 0
	done
	return 1
}

parse_args() {
	while (($#)); do
		case $1 in
			--platform)
				(($# >= 2)) || die "--platform requires arch or artix"
				PLATFORM=$2
				shift 2
				;;
			--components)
				(($# >= 2)) || die "--components requires a list"
				COMPONENTS_ARG=$2
				shift 2
				;;
			--no-packages)
				INSTALL_PACKAGES=false
				shift
				;;
			--no-extras)
				INSTALL_EXTRAS=false
				shift
				;;
			--with-repositories)
				REPOSITORY_MODE=yes
				shift
				;;
			--without-repositories)
				REPOSITORY_MODE=no
				shift
				;;
			--dry-run)
				DRY_RUN=true
				shift
				;;
			--yes|-y)
				ASSUME_YES=true
				shift
				;;
			--uninstall)
				UNINSTALL=true
				INSTALL_PACKAGES=false
				INSTALL_EXTRAS=false
				shift
				;;
			--help|-h)
				usage
				exit 0
				;;
			*) die "unknown option: $1" ;;
		esac
	done
}

choose_repositories() {
	$UNINSTALL && return 0

	case $REPOSITORY_MODE in
		yes) USE_ADDITIONAL_REPOS=true ;;
		no) USE_ADDITIONAL_REPOS=false ;;
		ask)
			if ! $INSTALL_PACKAGES; then
				USE_ADDITIONAL_REPOS=false
			elif $ASSUME_YES; then
				USE_ADDITIONAL_REPOS=true
			else
				local answer
				if [[ $PLATFORM == artix ]]; then
					read -r -p "Configure raf and protected Arch [extra] repositories? [Y/n] " answer || answer=""
				else
					read -r -p "Configure the raf package repository? [Y/n] " answer || answer=""
				fi
				[[ $answer != [nN] && $answer != [nN][oO] ]] && USE_ADDITIONAL_REPOS=true
			fi
			;;
	esac
	return 0
}

register_raf_key() {
	local fingerprint=8180ACCD03D345F7681D2D37DDCE5997AEB9743D
	local key_url=https://github.com/rozeraf/raf-repo/releases/download/x86_64/rozeraf-repo-key.asc

	log "register raf repository signing key"
	if $DRY_RUN; then
		print_command curl -fL -o rozeraf-repo-key.asc "$key_url"
		print_command gpg --show-keys --with-colons rozeraf-repo-key.asc
		print_command sudo pacman-key --add rozeraf-repo-key.asc
		print_command sudo pacman-key --lsign-key "$fingerprint"
		return 0
	fi

	local key_dir key_file downloaded_fingerprint
	key_dir=$(mktemp -d)
	key_file="$key_dir/rozeraf-repo-key.asc"
	curl -fL -o "$key_file" "$key_url"
	downloaded_fingerprint=$(gpg --show-keys --with-colons "$key_file" 2>/dev/null | \
		awk -F: '$1 == "fpr" { print $10; exit }')
	if [[ $downloaded_fingerprint != "$fingerprint" ]]; then
		rm -rf -- "$key_dir"
		die "raf signing key fingerprint mismatch: expected $fingerprint, got ${downloaded_fingerprint:-none}"
	fi
	sudo pacman-key --add "$key_file"
	sudo pacman-key --lsign-key "$fingerprint"
	rm -rf -- "$key_dir"
}

install_system_file() {
	local source=$1 target=$2 backup_relative backup
	if cmp -s -- "$source" "$target"; then
		SKIPPED+=("$target")
		return 0
	fi

	backup_relative=${target#/}
	backup="$BACKUP_DIR/$backup_relative"
	if [[ -e $target || -L $target ]]; then
		log "back up $target -> $backup"
		if ! $DRY_RUN; then
			mkdir -p -- "$(dirname -- "$backup")"
			cp -a -- "$target" "$backup"
		fi
		BACKUP_USED=true
		BACKED_UP+=("$target")
	fi
	run sudo install -Dm644 "$source" "$target"
	INSTALLED+=("$target")
}

configure_repositories() {
	$USE_ADDITIONAL_REPOS || return 0
	local repository_file="$SCRIPT_DIR/pacman/repositories-$PLATFORM.conf"
	local rendered
	rendered=$(mktemp)

	log "configure Pacman repositories for $PLATFORM"
	if ! confirm "Download and locally trust the raf repository signing key?"; then
		USE_ADDITIONAL_REPOS=false
		rm -f -- "$rendered"
		warn "raf key registration declined; using AUR and source-build fallbacks"
		return 0
	fi

	local bootstrap_packages=(curl ca-certificates gnupg)
	if [[ $PLATFORM == artix ]]; then
		bootstrap_packages+=(artix-archlinux-support)
	fi
	print_command sudo pacman -Syu --needed "${bootstrap_packages[@]}"
	if ! $DRY_RUN; then
		if [[ $PLATFORM == artix ]]; then
			pacman -Si artix-archlinux-support >/dev/null 2>&1 || die "Artix repository does not provide artix-archlinux-support"
		fi
		sudo pacman -Syu --needed --noconfirm "${bootstrap_packages[@]}"
	fi

	register_raf_key
	if [[ $PLATFORM == artix ]]; then
		run sudo install -Dm644 "$SCRIPT_DIR/pacman/hooks/00-block-systemd.hook" "/etc/pacman.d/hooks/00-block-systemd.hook"
		install_system_file "$SCRIPT_DIR/pacman/mirrorlist-arch" "/etc/pacman.d/mirrorlist-arch"
	fi
	if [[ $PLATFORM == artix ]]; then
		awk -v repository_file="$repository_file" -f "$SCRIPT_DIR/pacman/strip-managed-repositories.awk" /etc/pacman.conf > "$rendered"
		printf '\n' >> "$rendered"
		awk '1' "$repository_file" >> "$rendered"
	else
		awk -v repository_file="$repository_file" \
			-f "$SCRIPT_DIR/pacman/insert-raf-before-extra.awk" \
			/etc/pacman.conf > "$rendered"
	fi

	if cmp -s "$rendered" /etc/pacman.conf; then
		SKIPPED+=("/etc/pacman.conf")
	else
		log "back up /etc/pacman.conf -> $BACKUP_DIR/etc/pacman.conf"
		if ! $DRY_RUN; then
			mkdir -p -- "$BACKUP_DIR/etc"
			cp -- /etc/pacman.conf "$BACKUP_DIR/etc/pacman.conf"
		fi
		BACKUP_USED=true
		BACKED_UP+=("/etc/pacman.conf")
		run sudo install -Dm644 "$rendered" /etc/pacman.conf
		INSTALLED+=("/etc/pacman.conf")
	fi
	rm -f -- "$rendered"
	run sudo pacman -Syy
}

require_commands() {
	local command missing=()
	local required=(pacman awk realpath cmp mktemp find)
	$INSTALL_PACKAGES && required+=(sudo)
	for command in "${required[@]}"; do
		command -v "$command" >/dev/null 2>&1 || missing+=("$command")
	done
	((${#missing[@]} == 0)) || die "missing required commands: ${missing[*]}"
	if $INSTALL_PACKAGES && ! $DRY_RUN; then
		log "checking sudo access"
		sudo -v || die "sudo access is required to install packages"
	fi
}

detect_platform() {
	[[ -r /etc/os-release ]] || die "cannot read /etc/os-release"
	# shellcheck disable=SC1091
	source /etc/os-release
	case ${ID:-} in
		arch) printf 'arch\n' ;;
		artix) printf 'artix\n' ;;
		*) printf '\n' ;;
	esac
}

choose_platform() {
	local detected
	detected=$(detect_platform)

	if [[ -n $PLATFORM ]]; then
		[[ $PLATFORM == arch || $PLATFORM == artix ]] || die "unsupported platform: $PLATFORM"
		return
	fi

	if $ASSUME_YES && [[ -n $detected ]]; then
		PLATFORM=$detected
		return
	fi

	printf '\nSelect package source:\n'
	local arch_label="" artix_label=""
	if [[ $detected == arch ]]; then arch_label=" (detected)"; fi
	if [[ $detected == artix ]]; then artix_label=" (detected)"; fi
	printf '  1) Arch Linux%s\n' "$arch_label"
	printf '  2) Artix Linux%s\n' "$artix_label"
	local choice
	read -r -p "Choice [${detected:-none}]: " choice || choice=""
	case $choice in
		1|arch) PLATFORM=arch ;;
		2|artix) PLATFORM=artix ;;
		"")
			if [[ -n $detected ]]; then
				PLATFORM=$detected
			else
				die "platform selection is required"
			fi
			;;
		*) die "invalid platform selection" ;;
	esac
}

select_components() {
	local input component index
	if [[ -n $COMPONENTS_ARG ]]; then
		input=$COMPONENTS_ARG
	elif $ASSUME_YES; then
		input=all
	else
		printf '\nComponents:\n'
		for index in "${!ALL_COMPONENTS[@]}"; do
			printf '  %d) %s\n' "$((index + 1))" "${ALL_COMPONENTS[index]}"
		done
		read -r -p "Select numbers/names separated by commas [all]: " input || input=""
		input=${input:-all}
	fi

	if [[ $input == all ]]; then
		for component in "${ALL_COMPONENTS[@]}"; do
			SELECTED[$component]=1
		done
		return
	fi

	IFS=',' read -ra choices <<< "$input"
	for component in "${choices[@]}"; do
		component=${component//[[:space:]]/}
		if [[ $component =~ ^[0-9]+$ ]] && ((component >= 1 && component <= ${#ALL_COMPONENTS[@]})); then
			component=${ALL_COMPONENTS[component - 1]}
		fi
		contains_component "$component" || die "unknown component: $component"
		SELECTED[$component]=1
	done
	((${#SELECTED[@]})) || die "no components selected"

	# Starship and its repository-managed config are part of the Zsh setup.
	if [[ ${SELECTED[zsh]:-} ]]; then
		SELECTED[starship]=1
	fi
	if [[ ${SELECTED[noctalia]:-} ]]; then
		SELECTED[pipewire]=1
	fi
}

add_unique() {
	local array_name=$1 value=$2 current
	local -n array_ref=$array_name
	for current in "${array_ref[@]:-}"; do
		[[ $current == "$value" ]] && return
	done
	array_ref+=("$value")
}

resolve_packages() {
	REPO_PACKAGES=(base-devel git github-cli curl ca-certificates)
	AUR_PACKAGES=()

	if [[ ${SELECTED[niri]:-} ]]; then
		for package in niri xdg-desktop-portal xdg-desktop-portal-gtk xwayland-satellite wl-clipboard yazi polkit-gnome; do
			add_unique REPO_PACKAGES "$package"
		done
		[[ $PLATFORM == arch ]] && add_unique REPO_PACKAGES ly
		add_unique AUR_PACKAGES zen-browser-bin
	fi

	if [[ ${SELECTED[noctalia]:-} ]]; then
		# libdbusmenu-glib and cargo are needed by the noctalia-appmenu (global-menu) plugin.
		command -v cargo >/dev/null 2>&1 || add_unique REPO_PACKAGES rust
		for package in brightnessctl playerctl cliphist imagemagick jq polkit grim slurp tesseract tesseract-data-eng libdbusmenu-glib; do
			add_unique REPO_PACKAGES "$package"
		done
		if [[ $PLATFORM == arch || $USE_ADDITIONAL_REPOS == true ]]; then
			add_unique REPO_PACKAGES noctalia
		else
			add_unique AUR_PACKAGES noctalia-git
		fi
	fi

	if [[ ${SELECTED[pipewire]:-} ]]; then
		for package in pipewire wireplumber pipewire-pulse pipewire-alsa; do
			add_unique REPO_PACKAGES "$package"
		done
		if [[ $PLATFORM == artix ]]; then
			for package in pipewire-dinit pipewire-pulse-dinit wireplumber-dinit; do
				add_unique REPO_PACKAGES "$package"
			done
		fi
	fi

	if [[ ${SELECTED[ghostty]:-} ]]; then
		for package in ghostty otf-monaspace-nerd ttf-jetbrains-mono-nerd noto-fonts noto-fonts-emoji; do
			add_unique REPO_PACKAGES "$package"
		done
	fi

	if [[ ${SELECTED[nvim]:-} ]]; then
		# clang provides clang-format; the other formatters are used by conform.nvim.
		for package in neovim clang stylua python-black prettier ripgrep fd wl-clipboard; do
			add_unique REPO_PACKAGES "$package"
		done
	fi

	if [[ ${SELECTED[zsh]:-} ]]; then
		for package in zsh fzf zoxide ripgrep fd bat wl-clipboard openssh zsh-autosuggestions zsh-history-substring-search zsh-syntax-highlighting; do
			add_unique REPO_PACKAGES "$package"
		done
	fi

	[[ ${SELECTED[starship]:-} ]] && add_unique REPO_PACKAGES starship

	if [[ ${SELECTED[fastfetch]:-} ]]; then
		for package in fastfetch jq; do add_unique REPO_PACKAGES "$package"; done
		if $USE_ADDITIONAL_REPOS; then
			add_unique REPO_PACKAGES wallfetch
			add_unique REPO_PACKAGES desktop-stack
		else
			command -v cargo >/dev/null 2>&1 || add_unique REPO_PACKAGES rust
		fi
	fi

	if [[ ${SELECTED[elx]:-} ]]; then
		if $USE_ADDITIONAL_REPOS; then
			add_unique REPO_PACKAGES elx
		elif ! command -v cargo >/dev/null 2>&1; then
			add_unique REPO_PACKAGES rust
		fi
	fi

	if [[ ${SELECTED[apps]:-} ]]; then
		for package in yazi kitty btop zed; do
			add_unique REPO_PACKAGES "$package"
		done
		# yazi's <C-n> binding drags files with ripdrag.
		add_unique AUR_PACKAGES ripdrag
	fi

	if [[ ${SELECTED[tutors]:-} ]]; then
		add_unique REPO_PACKAGES clang
		add_unique REPO_PACKAGES make
	fi

	if ((${#AUR_PACKAGES[@]})) && ! command -v paru >/dev/null 2>&1 && ! command -v cargo >/dev/null 2>&1; then
		add_unique REPO_PACKAGES rust
	fi
}

verify_repo_packages() {
	local package missing=()
	for package in "${REPO_PACKAGES[@]}"; do
		pacman -Si "$package" >/dev/null 2>&1 || missing+=("$package")
	done
	if ((${#missing[@]})); then
		die "$PLATFORM repositories do not currently provide: ${missing[*]}. Check enabled repositories before continuing."
	fi
}

install_repo_packages() {
	log "$PLATFORM repository packages (${#REPO_PACKAGES[@]}):"
	print_command sudo pacman -Syu --needed "${REPO_PACKAGES[@]}"
	confirm "Install these repository packages?" || {
		warn "repository package installation skipped"
		return
	}
	PACKAGE_SETUP_READY=true
	# A repository configured during a dry run is not yet visible to pacman.
	# Existing repositories can and should still be validated.
	if $DRY_RUN && $USE_ADDITIONAL_REPOS; then
		return 0
	fi
	verify_repo_packages
	if $DRY_RUN; then
		print_command sudo pacman -Syu --needed --noconfirm "${REPO_PACKAGES[@]}"
		return 0
	fi

	# pacman --noconfirm declines conflict removals, so an existing PulseAudio
	# install (an archinstall option) would abort the PipeWire transaction.
	local pacman_flags=(--needed --noconfirm)
	if [[ ${SELECTED[pipewire]:-} ]] && pacman -Qq pulseaudio >/dev/null 2>&1; then
		if confirm "PulseAudio is installed. Replace it with PipeWire?"; then
			pacman_flags+=(--ask=4)
		else
			warn "PulseAudio kept; the PipeWire packages will likely conflict"
		fi
	fi

	local attempt
	for attempt in 1 2; do
		if sudo pacman -Syu "${pacman_flags[@]}" "${REPO_PACKAGES[@]}"; then
			return 0
		fi
		if ((attempt == 1)); then
			warn "Pacman transaction failed; refreshing databases and retrying once with cached downloads"
			sudo pacman -Syy --noconfirm
		fi
	done
	die "Pacman package installation failed after two attempts"
}

ensure_paru() {
	command -v paru >/dev/null 2>&1 && return
	log "paru is required for AUR packages"
	local build_dir="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/paru"
	if $DRY_RUN; then
		print_command git clone https://aur.archlinux.org/paru.git "$build_dir"
		print_command makepkg -si --needed --noconfirm
		return
	fi
	rm -rf -- "$build_dir"
	mkdir -p -- "$(dirname -- "$build_dir")"
	git clone https://aur.archlinux.org/paru.git "$build_dir"
	(
		cd -- "$build_dir"
		makepkg -si --needed --noconfirm
	)
}

install_aur_packages() {
	((${#AUR_PACKAGES[@]})) || return 0
	log "AUR packages for $PLATFORM (${#AUR_PACKAGES[@]}):"
	print_command paru -S --needed "${AUR_PACKAGES[@]}"
	confirm "Build and install these AUR packages?" || {
		warn "AUR package installation skipped"
		return
	}
	ensure_paru
	if ! $DRY_RUN; then
		local package missing=()
		for package in "${AUR_PACKAGES[@]}"; do
			paru -Si "$package" >/dev/null 2>&1 || missing+=("$package")
		done
		((${#missing[@]} == 0)) || die "AUR does not currently provide: ${missing[*]}"
	fi
	run paru -S --needed --noconfirm "${AUR_PACKAGES[@]}"
}

relative_link_target() {
	local source=$1 target=$2
	realpath -m --relative-to="$(dirname -- "$target")" "$source"
}

link_path() {
	local source=$1 target=$2 allow_missing=${3:-false} relative current
	[[ -e $source || -L $source || $allow_missing == true ]] || die "missing repository path: $source"
	relative=$(relative_link_target "$source" "$target")

	if [[ -L $target ]]; then
		current=$(readlink -- "$target")
		if [[ $current == "$relative" ]] || [[ $(realpath -m -- "$(dirname -- "$target")/$current") == $(realpath -m -- "$source") ]]; then
			SKIPPED+=("$target")
			return
		fi
	fi

	# A parent directory already links into the repository (for example
	# ~/.config/nvim -> dotfiles/nvim): the target *is* the source. Moving it
	# away would remove the file from the repository.
	if [[ -e $target ]] && [[ $(realpath -- "$target") == $(realpath -m -- "$source") ]]; then
		SKIPPED+=("$target")
		return
	fi

	if [[ -e $target || -L $target ]]; then
		local backup_relative=${target#"$HOME"/}
		local backup="$BACKUP_DIR/$backup_relative"
		log "back up $target -> $backup"
		if ! $DRY_RUN; then
			mkdir -p -- "$(dirname -- "$backup")"
			mv -- "$target" "$backup"
		fi
		BACKUP_USED=true
		BACKED_UP+=("$target")
	fi

	if $DRY_RUN; then
		print_command mkdir -p "$(dirname -- "$target")"
		print_command ln -s "$relative" "$target"
	else
		mkdir -p -- "$(dirname -- "$target")"
		ln -s -- "$relative" "$target"
	fi
	INSTALLED+=("$target")
}

unlink_path() {
	local source=$1 target=$2
	if [[ -L $target ]] && [[ $(realpath -m -- "$target") == $(realpath -m -- "$source") ]]; then
		run rm -- "$target"
		INSTALLED+=("removed $target")
	else
		SKIPPED+=("$target")
	fi
}

seed_directory() {
	local source=$1 target=$2
	[[ -d $source ]] || die "missing repository directory: $source"

	# This is an editable runtime copy. Never replace an existing real directory,
	# even when the application has changed it since the initial installation.
	if [[ -d $target && ! -L $target ]]; then
		SKIPPED+=("$target")
		return 0
	fi

	if [[ -e $target || -L $target ]]; then
		local backup_relative=${target#"$HOME"/}
		local backup="$BACKUP_DIR/$backup_relative"
		log "back up $target -> $backup"
		if ! $DRY_RUN; then
			mkdir -p -- "$(dirname -- "$backup")"
			mv -- "$target" "$backup"
		fi
		BACKUP_USED=true
		BACKED_UP+=("$target")
	fi

	if $DRY_RUN; then
		print_command mkdir -p "$(dirname -- "$target")"
		print_command cp -a "$source" "$target"
	else
		mkdir -p -- "$(dirname -- "$target")"
		cp -a -- "$source" "$target"
	fi
	INSTALLED+=("$target")
}

# Copy each file that is missing in the target directory. Existing files are
# never replaced, so the directory stays an ordinary user-owned collection.
seed_files() {
	local source_dir=$1 target_dir=$2 source target
	[[ -d $source_dir ]] || die "missing repository directory: $source_dir"
	run mkdir -p "$target_dir"
	for source in "$source_dir"/*; do
		[[ -f $source ]] || continue
		target="$target_dir/$(basename -- "$source")"
		if [[ -e $target || -L $target ]]; then
			SKIPPED+=("$target")
		else
			run cp -p "$source" "$target"
			INSTALLED+=("$target")
		fi
	done
}

# Copy a single file only when the target is missing. Used for configs that the
# application rewrites with an atomic rename, which would replace a symlink.
seed_file() {
	local source=$1 target=$2
	[[ -f $source ]] || die "missing repository file: $source"
	if [[ -e $target || -L $target ]]; then
		SKIPPED+=("$target")
		return 0
	fi
	run mkdir -p "$(dirname -- "$target")"
	run cp -p "$source" "$target"
	INSTALLED+=("$target")
}

remove_copied_file() {
	local source=$1 target=$2
	if [[ -f $target && ! -L $target ]] && cmp -s -- "$source" "$target"; then
		run rm -- "$target"
		INSTALLED+=("removed $target")
	else
		SKIPPED+=("$target")
	fi
}

remove_copied_directory() {
	local source=$1 target=$2
	if [[ -d $target && ! -L $target ]] && diff -qr -- "$source" "$target" >/dev/null 2>&1; then
		run rm -r -- "$target"
		INSTALLED+=("removed $target")
	else
		warn "keep modified or unmanaged directory: $target"
		SKIPPED+=("$target")
	fi
}

deploy_component() {
	local component=$1 action=link_path
	$UNINSTALL && action=unlink_path
	case $component in
		niri)
			$action "$SCRIPT_DIR/niri/config.kdl" "$HOME/.config/niri/config.kdl"
			$action "$SCRIPT_DIR/niri/noctalia.kdl" "$HOME/.config/niri/noctalia.kdl"
			# Provides the custom:reverse_tilde option used in config.kdl.
			$action "$SCRIPT_DIR/xkb/symbols/custom" "$HOME/.config/xkb/symbols/custom"
			$action "$SCRIPT_DIR/xkb/rules/evdev" "$HOME/.config/xkb/rules/evdev"
			;;
		noctalia)
			if $UNINSTALL; then
				unlink_path "$HOME/.config/noctalia" "$HOME/.local/state/noctalia"
				remove_copied_directory "$SCRIPT_DIR/noctalia" "$HOME/.config/noctalia"
			else
				seed_directory "$SCRIPT_DIR/noctalia" "$HOME/.config/noctalia"
				link_path "$HOME/.config/noctalia" "$HOME/.local/state/noctalia" true
				seed_files "$SCRIPT_DIR/wallpapers" "$HOME/Pictures/Wallpapers"
			fi
			;;
		pipewire)
			$action "$SCRIPT_DIR/pipewire/bass-eq.txt" "$HOME/.config/pipewire/bass-eq.txt"
			$action "$SCRIPT_DIR/pipewire/pipewire.conf.d/bass-eq.conf.disabled" "$HOME/.config/pipewire/pipewire.conf.d/bass-eq.conf.disabled"
			$action "$SCRIPT_DIR/pipewire/wireplumber.conf.d/90-mchose-bass-eq.conf" "$HOME/.config/wireplumber/wireplumber.conf.d/90-mchose-bass-eq.conf"
			;;
		ghostty)
			$action "$SCRIPT_DIR/ghostty/config" "$HOME/.config/ghostty/config"
			$action "$SCRIPT_DIR/ghostty/gtk.css" "$HOME/.config/ghostty/gtk.css"
			$action "$SCRIPT_DIR/ghostty/themes/noctalia" "$HOME/.config/ghostty/themes/noctalia"
			;;
		nvim)
			$action "$SCRIPT_DIR/nvim/init.lua" "$HOME/.config/nvim/init.lua"
			$action "$SCRIPT_DIR/nvim/lua" "$HOME/.config/nvim/lua"
			$action "$SCRIPT_DIR/nvim/lazy-lock.json" "$HOME/.config/nvim/lazy-lock.json"
			;;
		zsh)
			$action "$SCRIPT_DIR/zsh/.zshrc" "$HOME/.zshrc"
			$action "$SCRIPT_DIR/zsh/aliases.zsh" "$HOME/.config/zsh/aliases.zsh"
			$action "$SCRIPT_DIR/zsh/functions.zsh" "$HOME/.config/zsh/functions.zsh"
			;;
		starship)
			$action "$SCRIPT_DIR/starship/starship.toml" "$HOME/.config/starship.toml"
			;;
		fastfetch)
			$action "$SCRIPT_DIR/fastfetch/config.jsonc" "$HOME/.config/fastfetch/config.jsonc"
			$action "$SCRIPT_DIR/fastfetch/logo" "$HOME/.config/fastfetch/logo"
			$action "$SCRIPT_DIR/wallfetch/config.toml" "$HOME/.config/wallfetch/config.toml"
			$action "$SCRIPT_DIR/wallfetch/template" "$HOME/.config/wallfetch/template"
			;;
		elx)
			$action "$SCRIPT_DIR/elx/config.toml" "$HOME/.config/elx/config.toml"
			;;
		apps)
			$action "$SCRIPT_DIR/yazi/keymap.toml" "$HOME/.config/yazi/keymap.toml"
			$action "$SCRIPT_DIR/yazi/theme.toml" "$HOME/.config/yazi/theme.toml"
			$action "$SCRIPT_DIR/kitty/kitty.conf" "$HOME/.config/kitty/kitty.conf"
			$action "$SCRIPT_DIR/chromium/chromium-flags.conf" "$HOME/.config/chromium-flags.conf"
			# btop, Zed and xdg-mime rewrite these files, so they are seeded copies.
			local seed=seed_file
			$UNINSTALL && seed=remove_copied_file
			$seed "$SCRIPT_DIR/btop/btop.conf" "$HOME/.config/btop/btop.conf"
			$seed "$SCRIPT_DIR/zed/settings.json" "$HOME/.config/zed/settings.json"
			$seed "$SCRIPT_DIR/xdg/mimeapps.list" "$HOME/.config/mimeapps.list"
			;;
		services) ;;
		tutors) ;;
	esac
}

ensure_repo() {
	local url=$1 directory=$2
	if [[ -d $directory/.git ]]; then
		print_command env GIT_TERMINAL_PROMPT=0 git -c credential.helper= -C "$directory" pull --ff-only
		if ! $DRY_RUN && ! env GIT_TERMINAL_PROMPT=0 git -c credential.helper= -C "$directory" pull --ff-only; then
			warn "cannot fast-forward $directory; using the existing checkout"
		fi
	elif [[ -d $directory ]] && [[ -z $(find "$directory" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
		run rmdir -- "$directory"
		run env GIT_TERMINAL_PROMPT=0 git -c credential.helper= clone "$url" "$directory"
	elif [[ -e $directory ]]; then
		die "$directory exists but is not a Git repository"
	else
		run env GIT_TERMINAL_PROMPT=0 git -c credential.helper= clone "$url" "$directory"
	fi
}

# noctalia-appmenu provides the raf/global-menu plugin used by the "appmenu"
# bar widget. The repository is private, so cloning relies on an existing
# checkout or on Git credentials (for example `gh auth setup-git`). Without
# access the step is skipped and the rest of the setup continues.
install_appmenu() {
	local directory=$1
	local url=https://github.com/rozeraf/noctalia-appmenu.git
	if [[ ! -d $directory/.git ]]; then
		print_command env GIT_TERMINAL_PROMPT=0 git clone "$url" "$directory"
		if ! $DRY_RUN; then
			local clone=(env GIT_TERMINAL_PROMPT=0 git)
			if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
				clone+=(-c credential.helper= -c 'credential.helper=!gh auth git-credential')
			fi
			if ! "${clone[@]}" clone "$url" "$directory"; then
				warn "cannot clone private $url; the appmenu widget stays empty."
				warn "run 'gh auth login', then: ./install.sh --components noctalia"
				return 0
			fi
		fi
	else
		print_command git -C "$directory" pull --ff-only
		if ! $DRY_RUN && ! env GIT_TERMINAL_PROMPT=0 git -C "$directory" pull --ff-only; then
			warn "cannot fast-forward $directory; using the existing checkout"
		fi
	fi
	run_optional "$directory/install.sh"
}

install_source_tools() {
	local projects_dir=${PROJECTS_DIR:-$HOME/projects}

	if [[ ${SELECTED[fastfetch]:-} ]] && ! $USE_ADDITIONAL_REPOS; then
		ensure_repo https://github.com/rozeraf/wallfetch.git "$projects_dir/wallfetch"
		run make -C "$projects_dir/wallfetch" PREFIX="$HOME/.local" install

		ensure_repo https://github.com/rozeraf/desktop-stack.git "$projects_dir/desktop-stack"
		run cargo build --release --manifest-path "$projects_dir/desktop-stack/Cargo.toml"
		run install -Dm755 "$projects_dir/desktop-stack/target/release/desktop-stack" "$HOME/.local/bin/desktop-stack"
	fi

	if [[ ${SELECTED[elx]:-} ]] && ! $USE_ADDITIONAL_REPOS; then
		ensure_repo https://github.com/rozeraf/elx.git "$projects_dir/elx"
		run make -C "$projects_dir/elx" install
	fi

	if [[ ${SELECTED[noctalia]:-} ]]; then
		install_appmenu "$projects_dir/noctalia-appmenu"
	fi

	if [[ ${SELECTED[tutors]:-} ]]; then
		ensure_repo https://github.com/rozeraf/tutors.git "$projects_dir/tutors"
		run make -C "$projects_dir/tutors" PREFIX="$HOME/.local" install
	fi
}

install_zsh_integrations() {
	[[ ${SELECTED[zsh]:-} ]] || return 0
	ensure_repo https://github.com/Aloxaf/fzf-tab.git "$HOME/.local/share/zsh/fzf-tab"
}

find_dinit_user_service() {
	local service=$1 candidate
	for candidate in "/etc/dinit.d/user/$service" "/usr/lib/dinit.d/user/$service"; do
		if [[ -e $candidate || -L $candidate ]]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	return 1
}

activate_pipewire() {
	[[ ${SELECTED[pipewire]:-} ]] || return 0
	if $UNINSTALL; then
		if [[ $PLATFORM == artix ]]; then
			local service service_path
			for service in pipewire pipewire-pulse wireplumber; do
				service_path=$(find_dinit_user_service "$service" || true)
				if [[ -n $service_path ]]; then
					unlink_path "$service_path" "$HOME/.config/dinit.d/boot.d/$service"
				else
					warn "cannot verify Dinit service link without its package: $service"
				fi
			done
		fi
		return 0
	fi
	$PACKAGE_SETUP_READY || return 0

	log "enable and start PipeWire audio services"
	if [[ $PLATFORM == artix ]]; then
		local service service_path
		for service in pipewire pipewire-pulse wireplumber; do
			service_path=$(find_dinit_user_service "$service" || true)
			if [[ -z $service_path ]]; then
				warn "Dinit user service is missing after package installation: $service"
				continue
			fi
			link_path "$service_path" "$HOME/.config/dinit.d/boot.d/$service"
			run_optional dinitctl --user start "$service"
		done
	else
		run_optional systemctl --user enable pipewire.service pipewire-pulse.service wireplumber.service
		run_optional systemctl --user start pipewire.service pipewire-pulse.service wireplumber.service
	fi
}

activate_ssh_agent() {
	[[ ${SELECTED[zsh]:-} ]] || return 0
	[[ $PLATFORM == arch ]] || return 0
	local source="$SCRIPT_DIR/systemd/ssh-agent.service"
	local target="$HOME/.config/systemd/user/ssh-agent.service"
	if $UNINSTALL; then
		if [[ -L $target ]] && command -v systemctl >/dev/null 2>&1; then
			run_optional systemctl --user disable --now ssh-agent.service
		fi
		unlink_path "$source" "$target"
		return 0
	fi
	link_path "$source" "$target"
	$PACKAGE_SETUP_READY || return 0
	log "enable ssh-agent user service"
	run_optional systemctl --user daemon-reload
	run_optional systemctl --user enable --now ssh-agent.service
}

# Personal project services (systemd user units, Arch only). A unit is enabled
# only when its binary has been built; otherwise it is just linked.
USER_SERVICES=(nexus-backend nexus-bot tlsfrag)

activate_user_services() {
	[[ ${SELECTED[services]:-} ]] || return 0
	if [[ $PLATFORM != arch ]]; then
		warn "services: systemd user units are Arch-only; Artix uses the Dinit files in each project"
		return 0
	fi
	local service source target binary
	for service in "${USER_SERVICES[@]}"; do
		source="$SCRIPT_DIR/systemd/$service.service"
		target="$HOME/.config/systemd/user/$service.service"
		if $UNINSTALL; then
			if [[ -L $target ]] && command -v systemctl >/dev/null 2>&1; then
				run_optional systemctl --user disable --now "$service.service"
			fi
			unlink_path "$source" "$target"
		else
			link_path "$source" "$target"
		fi
	done
	$UNINSTALL && return 0
	run_optional systemctl --user daemon-reload
	for service in "${USER_SERVICES[@]}"; do
		binary=$(sed -n 's/^ExecStart=\([^ ]*\).*/\1/p' "$SCRIPT_DIR/systemd/$service.service")
		binary=${binary//%h/$HOME}
		if [[ -x $binary ]]; then
			run_optional systemctl --user enable --now "$service.service"
		else
			warn "services: $binary is not built yet; enable later with: systemctl --user enable --now $service"
		fi
	done
}

enable_display_manager() {
	[[ ${SELECTED[niri]:-} ]] || return 0
	[[ $PLATFORM == arch ]] || return 0
	$UNINSTALL && return 0
	$PACKAGE_SETUP_READY || return 0

	if [[ -e /etc/systemd/system/display-manager.service ]]; then
		log "display manager already enabled: $(readlink -f /etc/systemd/system/display-manager.service)"
		return 0
	fi
	if ! $DRY_RUN && [[ ! -e /usr/lib/systemd/system/ly@.service && ! -e /usr/lib/systemd/system/ly.service ]]; then
		warn "ly is not installed; start Niri manually with niri-session"
		return 0
	fi
	confirm "Enable the ly display manager on boot?" || return 0
	if [[ -e /usr/lib/systemd/system/ly.service ]]; then
		run sudo systemctl enable ly.service
	else
		# ly >= 1.1 is a templated unit that takes over a TTY.
		run_optional sudo systemctl disable getty@tty2.service
		run sudo systemctl enable ly@tty2.service
	fi
}

set_default_shell() {
	[[ ${SELECTED[zsh]:-} ]] || return 0
	$UNINSTALL && return 0
	$PACKAGE_SETUP_READY || return 0
	local zsh_path current_shell
	# chsh only accepts paths listed in /etc/shells; prefer the canonical one
	# over whatever PATH resolves first (for example /usr/sbin/zsh).
	if [[ -x /usr/bin/zsh ]]; then
		zsh_path=/usr/bin/zsh
	else
		zsh_path=$(command -v zsh 2>/dev/null) || return 0
	fi
	current_shell=$(getent passwd "$(id -un)" | cut -d: -f7)
	[[ $(realpath -m -- "${current_shell:-/}") == $(realpath -m -- "$zsh_path") ]] && return 0
	confirm "Set Zsh as the login shell for ${USER:-$(id -un)}?" || return 0
	run chsh -s "$zsh_path"
}

print_summary() {
	printf '\n\033[1mSummary\033[0m\n'
	printf '  platform: %s\n' "$PLATFORM"
	printf '  changed:  %d\n' "${#INSTALLED[@]}"
	printf '  skipped:  %d\n' "${#SKIPPED[@]}"
	printf '  backups:  %d\n' "${#BACKED_UP[@]}"
	if $BACKUP_USED; then
		printf '  backup directory: %s\n' "$BACKUP_DIR"
	fi
	if ! $UNINSTALL; then
		printf '\nReboot (or log out) and select the Niri session to start the desktop.\n'
	fi
}

main() {
	parse_args "$@"
	[[ $EUID -ne 0 ]] || die "run this installer as a regular user, not root"
	require_commands
	choose_platform
	select_components
	choose_repositories

	log "platform: $PLATFORM"
	log "components: ${!SELECTED[*]}"
	$DRY_RUN && warn "dry-run mode: no changes will be made"

	if ! $UNINSTALL; then
		configure_repositories
	fi
	log "additional repositories: $USE_ADDITIONAL_REPOS"

	if $INSTALL_PACKAGES && ! $UNINSTALL; then
		resolve_packages
		install_repo_packages
		if $PACKAGE_SETUP_READY; then
			install_aur_packages
			install_zsh_integrations
		fi
	fi

	local component
	for component in "${ALL_COMPONENTS[@]}"; do
		[[ ${SELECTED[$component]:-} ]] && deploy_component "$component"
	done
	activate_pipewire
	activate_ssh_agent
	activate_user_services

	if $INSTALL_PACKAGES && $PACKAGE_SETUP_READY && $INSTALL_EXTRAS && ! $UNINSTALL; then
		confirm "Install/update source-built tools and integrations?" && install_source_tools
	fi

	enable_display_manager
	set_default_shell
	print_summary
}

main "$@"
