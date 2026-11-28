#!/usr/bin/env bash

set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT

fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

run_installer() {
	HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
		--platform artix \
		--components elx \
		--no-packages \
		--no-extras \
		--yes \
		"$@"
}

printf 'test: clean install\n'
run_installer >/dev/null
target="$TEST_ROOT/.config/elx/config.toml"
[[ -L $target ]] || fail "elx config was not linked"
[[ $(realpath -- "$target") == "$REPO_DIR/elx/config.toml" ]] || fail "link points to the wrong source"

printf 'test: repeated install\n'
output=$(run_installer)
[[ $output == *"skipped:  1"* ]] || fail "repeated install was not skipped"

printf 'test: conflicting file backup\n'
rm -- "$target"
printf 'local config\n' > "$target"
run_installer >/dev/null
[[ -L $target ]] || fail "conflicting file was not replaced with a link"
backup=$(find "$TEST_ROOT/.local/state/dotfiles-backups" -type f -name config.toml -print -quit)
[[ -n $backup ]] || fail "conflicting file was not backed up"
[[ $(<"$backup") == "local config" ]] || fail "backup content changed"

printf 'test: dry run\n'
rm -- "$target"
HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components elx \
	--no-packages \
	--no-extras \
	--dry-run \
	--yes >/dev/null
[[ ! -e $target && ! -L $target ]] || fail "dry run changed the target"

printf 'test: uninstall\n'
run_installer >/dev/null
run_installer --uninstall >/dev/null
[[ ! -e $target && ! -L $target ]] || fail "uninstall did not remove the managed link"

printf 'test: missing repository dependency\n'
fake_bin="$TEST_ROOT/fake-bin"
mkdir -p -- "$fake_bin"
printf '#!/usr/bin/env bash\nexit 1\n' > "$fake_bin/pacman"
chmod +x "$fake_bin/pacman"
if PATH="$fake_bin:$PATH" HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components elx \
	--dry-run \
	--without-repositories \
	--no-extras \
	--yes >/dev/null 2>&1; then
	fail "missing repository dependency was not detected"
fi

printf 'test: additional repository package plan\n'
output=$(HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia,fastfetch,elx \
	--with-repositories \
	--dry-run \
	--yes)
[[ $output == *"artix-archlinux-support"* ]] || fail "Artix compatibility support was not planned"
[[ $output == *"00-block-systemd.hook"* ]] || fail "systemd protection hook was not planned"
[[ $output == *"pacman/mirrorlist-arch /etc/pacman.d/mirrorlist-arch"* ]] || \
	fail "resilient Arch mirror list was not planned"
[[ $output == *"rozeraf-repo-key.asc"* ]] || fail "raf signing key download was not planned"
[[ $output == *"pacman-key --add"* ]] || fail "raf signing key import was not planned"
[[ $output == *"pacman-key --lsign-key 8180ACCD03D345F7681D2D37DDCE5997AEB9743D"* ]] || \
	fail "raf signing key trust was not planned"
for package in noctalia wallfetch desktop-stack elx; do
	[[ $output == *" $package"* ]] || fail "$package repository package was not planned"
done
[[ $output != *"noctalia-git"* ]] || fail "repository mode retained the Noctalia AUR fallback"

printf 'test: fallback package plan\n'
output=$(HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia,fastfetch,elx \
	--without-repositories \
	--dry-run \
	--yes)
[[ $output == *"noctalia-git"* ]] || fail "Noctalia AUR fallback was not planned"
[[ $output == *"github.com/rozeraf/wallfetch.git"* ]] || fail "wallfetch source fallback was not planned"
[[ $output == *"github.com/rozeraf/desktop-stack.git"* ]] || fail "desktop-stack source fallback was not planned"
[[ $output == *"github.com/rozeraf/elx.git"* ]] || fail "elx source fallback was not planned"

printf 'test: signing key decline selects fallback\n'
output=$(printf 'n\ny\ny\ny\n' | HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia,fastfetch \
	--with-repositories \
	--dry-run 2>&1)
[[ $output == *"additional repositories: false"* ]] || fail "key decline did not disable additional repositories"
[[ $output == *"noctalia-git"* ]] || fail "key decline did not select the Noctalia fallback"
[[ $output == *"github.com/rozeraf/wallfetch.git"* ]] || fail "key decline did not select source builds"
[[ $output != *"artix-archlinux-support"* ]] || fail "key decline still modified Artix repository support"

printf 'test: interactive repository decline\n'
output=$(printf 'n\ny\ny\n' | HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components tutors \
	--dry-run)
[[ $output == *"additional repositories: false"* ]] || fail "repository decline did not select fallback mode"
[[ $output == *"github.com/rozeraf/tutors.git"* ]] || fail "repository decline did not continue to tutors source build"

printf 'test: package installation decline\n'
output=$(printf 'n\ny\n' | HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components tutors \
	--without-repositories \
	--dry-run 2>&1)
[[ $output == *"repository package installation skipped"* ]] || fail "package decline was not reported"
[[ $output != *"github.com/rozeraf/tutors.git"* ]] || fail "source build continued after package decline"

printf 'test: config-only mode has no source actions\n'
output=$(HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components nvim,tutors \
	--no-packages \
	--dry-run \
	--yes)
[[ $output != *"github.com/rozeraf/tutors.git"* ]] || fail "config-only mode cloned tutors"
[[ $output != *"uv tool install"* ]] || fail "config-only mode installed Python tools"
[[ $output != *"cargo install"* ]] || fail "config-only mode installed Rust tools"
[[ $output != *"bun add"* ]] || fail "config-only mode installed JavaScript tools"

printf 'test: optional zsh integrations\n'
# shellcheck disable=SC2016
grep -Fq '[[ -r $HOME/.local/share/zsh/fzf-tab/fzf-tab.plugin.zsh ]]' "$REPO_DIR/zsh/.zshrc" || \
	fail "fzf-tab is sourced without an existence check"
! grep -q 'starship' "$REPO_DIR/zsh/.zshrc" || fail "zshrc still references Starship"
zsh -n "$REPO_DIR/zsh/.zshrc" "$REPO_DIR/zsh/prompt.zsh" || fail "zsh config has syntax errors"

printf 'test: complete Zsh component plan\n'
output=$(HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components zsh \
	--without-repositories \
	--no-extras \
	--dry-run \
	--yes)
[[ $output != *" starship"* ]] || fail "Zsh component still includes the Starship package"
[[ $output == *"$REPO_DIR/zsh/prompt.zsh"* ]] || fail "Zsh component did not deploy the prompt"
[[ $output == *"github.com/Aloxaf/fzf-tab.git"* ]] || fail "Zsh component did not clone fzf-tab"
[[ $output == *"GIT_TERMINAL_PROMPT=0"* && $output == *"credential.helper="* ]] || \
	fail "public clone could still invoke a broken GitHub credential helper"

printf 'test: config-only Zsh does not change login shell\n'
output=$(SHELL=/bin/sh HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components zsh \
	--no-packages \
	--dry-run \
	--yes)
[[ $output != *"chsh "* ]] || fail "config-only mode attempted to change the login shell"

printf 'test: PipeWire component plan\n'
output=$(HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform artix \
	--components pipewire \
	--without-repositories \
	--dry-run \
	--yes)
for package in pipewire wireplumber pipewire-pulse pipewire-alsa pipewire-dinit pipewire-pulse-dinit wireplumber-dinit; do
	[[ $output == *" $package"* ]] || fail "$package was not included in the PipeWire package plan"
done
[[ $output != *" pipewire-jack"* ]] || fail "conflict-prone JACK replacement was included by default"
[[ $output == *"90-mchose-bass-eq.conf"* ]] || fail "WirePlumber EQ config was not deployed"
for service in pipewire pipewire-pulse wireplumber; do
	[[ $output == *".config/dinit.d/boot.d/$service"* ]] || fail "$service Dinit activation was not planned"
	[[ $output == *"dinitctl --user start $service"* ]] || fail "$service start was not planned"
done

printf 'test: PipeWire Arch service plan\n'
output=$(HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform arch \
	--components pipewire \
	--with-repositories \
	--dry-run \
	--yes)
[[ $output == *"systemctl --user enable pipewire.service pipewire-pulse.service wireplumber.service"* ]] || \
	fail "PipeWire systemd enablement was not planned"
[[ $output == *"systemctl --user start pipewire.service pipewire-pulse.service wireplumber.service"* ]] || \
	fail "PipeWire systemd start was not planned"

printf 'test: Noctalia state directory layout\n'
noctalia_home="$TEST_ROOT/noctalia-home"
mkdir -p -- "$noctalia_home"
HOME=$noctalia_home "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia \
	--no-packages \
	--no-extras \
	--yes >/dev/null
[[ -d $noctalia_home/.config/noctalia && ! -L $noctalia_home/.config/noctalia ]] || \
	fail "Noctalia config was not copied as a regular directory"
diff -qr "$REPO_DIR/noctalia" "$noctalia_home/.config/noctalia" >/dev/null || \
	fail "Noctalia config copy differs from the repository defaults"
[[ -L $noctalia_home/.local/state/noctalia ]] || fail "Noctalia state directory was not linked"
[[ $(realpath -- "$noctalia_home/.local/state/noctalia") == "$noctalia_home/.config/noctalia" ]] || \
	fail "Noctalia state link does not point to the config copy"
output=$(HOME=$noctalia_home "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia \
	--no-packages \
	--no-extras \
	--yes)
[[ $output == *"changed:  0"* && $output == *"backups:  0"* ]] || \
	fail "repeated Noctalia setup was not idempotent"
HOME=$noctalia_home "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia \
	--uninstall \
	--yes >/dev/null
[[ ! -e $noctalia_home/.local/state/noctalia && ! -L $noctalia_home/.local/state/noctalia ]] || \
	fail "Noctalia state link survived uninstall"
[[ ! -e $noctalia_home/.config/noctalia ]] || fail "unchanged Noctalia config copy survived uninstall"

printf 'test: modified Noctalia config preservation\n'
HOME=$noctalia_home "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia \
	--no-packages \
	--no-extras \
	--yes >/dev/null
printf '\n# local change\n' >> "$noctalia_home/.config/noctalia/settings.toml"
HOME=$noctalia_home "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia \
	--no-packages \
	--no-extras \
	--yes >/dev/null
grep -Fq '# local change' "$noctalia_home/.config/noctalia/settings.toml" || \
	fail "repeated setup replaced modified Noctalia config"
HOME=$noctalia_home "$REPO_DIR/install.sh" \
	--platform artix \
	--components noctalia \
	--uninstall \
	--yes >/dev/null
[[ -d $noctalia_home/.config/noctalia ]] || fail "uninstall removed modified Noctalia config"
[[ ! -e $noctalia_home/.local/state/noctalia && ! -L $noctalia_home/.local/state/noctalia ]] || \
	fail "Noctalia state link survived modified-config uninstall"

printf 'test: Arch desktop and ssh-agent plan\n'
output=$(HOME=$TEST_ROOT "$REPO_DIR/install.sh" \
	--platform arch \
	--components niri,zsh,nvim \
	--without-repositories \
	--no-extras \
	--dry-run \
	--yes)
for package in yazi ly openssh stylua python-black prettier; do
	[[ $output == *" $package "* ]] || fail "$package was not included in the Arch package plan"
done
[[ $output == *"systemd/ssh-agent.service"* ]] || fail "ssh-agent user unit was not deployed"
[[ $output == *"systemctl --user enable --now ssh-agent.service"* ]] || fail "ssh-agent was not enabled"
[[ $output != *"cargo install"* && $output != *"bun add"* ]] || fail "formatters are still built from source"

printf 'test: pacman.conf rendering is idempotent\n'
conf="$TEST_ROOT/pacman.conf"
printf '[options]\nHoldPkg = pacman\n\n[core]\nInclude = /etc/pacman.d/mirrorlist\n\n[extra]\nInclude = /etc/pacman.d/mirrorlist\n' > "$conf"
render_arch() {
	awk -v repository_file="$REPO_DIR/pacman/repositories-arch.conf" \
		-f "$REPO_DIR/pacman/insert-raf-before-extra.awk" "$1"
}
render_artix() {
	awk -v repository_file="$REPO_DIR/pacman/repositories-artix.conf" \
		-f "$REPO_DIR/pacman/strip-managed-repositories.awk" "$1"
	printf '\n'
	awk '1' "$REPO_DIR/pacman/repositories-artix.conf"
}
for renderer in render_arch render_artix; do
	"$renderer" "$conf" > "$TEST_ROOT/once"
	"$renderer" "$TEST_ROOT/once" > "$TEST_ROOT/twice"
	cmp -s "$TEST_ROOT/once" "$TEST_ROOT/twice" || fail "$renderer is not idempotent"
done

printf 'test: symlinked parent directory keeps repository files\n'
parent_home="$TEST_ROOT/parent-home"
mkdir -p -- "$parent_home/.config"
ln -s -- "$REPO_DIR/nvim" "$parent_home/.config/nvim"
HOME=$parent_home "$REPO_DIR/install.sh" \
	--platform arch \
	--components nvim \
	--no-packages \
	--yes >/dev/null
[[ -f $REPO_DIR/nvim/init.lua && ! -L $REPO_DIR/nvim/init.lua ]] || \
	fail "installer replaced a repository file through a symlinked parent"
[[ -d $REPO_DIR/nvim/lua && ! -L $REPO_DIR/nvim/lua ]] || \
	fail "installer replaced a repository directory through a symlinked parent"

printf 'test: wallpapers are seeded without overwriting\n'
wall_home="$TEST_ROOT/wall-home"
mkdir -p -- "$wall_home/Pictures/Wallpapers"
printf 'mine\n' > "$wall_home/Pictures/Wallpapers/overlapping-pills-1920x1080.png"
HOME=$wall_home "$REPO_DIR/install.sh" --platform arch --components noctalia --no-packages --yes >/dev/null
[[ $(<"$wall_home/Pictures/Wallpapers/overlapping-pills-1920x1080.png") == mine ]] || fail "existing wallpaper was overwritten"
cmp -s "$REPO_DIR/wallpapers/overlapping-pills-1920x1080(1).png" "$wall_home/Pictures/Wallpapers/overlapping-pills-1920x1080(1).png" || \
	fail "wallpaper referenced by Noctalia settings was not copied"

printf 'PASS\n'
