#!/usr/bin/env bash
# Installs the Zen autoconfig (zen/autoconfig) into /opt/zen-browser-bin and a pacman hook
# that restores it after every zen-browser-bin upgrade. Needs sudo. Restart Zen afterwards.
set -euo pipefail

if [[ ${1:-} == -h || ${1:-} == --help ]]; then
	echo "usage: $(basename "$0") [--uninstall]"
	echo "Copies zen/autoconfig to /etc/zen-autoconfig and /opt/zen-browser-bin,"
	echo "installs /etc/pacman.d/hooks/zen-autoconfig.hook. --uninstall removes all of it."
	exit 0
fi

src=$(cd "$(dirname "$0")/../autoconfig" && pwd)
app=/opt/zen-browser-bin

if [[ ${1:-} == --uninstall ]]; then
	sudo rm -f "$app/autoconfig.cfg" "$app/defaults/pref/autoconfig.js" \
		/etc/pacman.d/hooks/zen-autoconfig.hook
	sudo rm -rf /etc/zen-autoconfig
	echo "removed; restart Zen"
	exit 0
fi

sudo install -Dm644 "$src/autoconfig.cfg" /etc/zen-autoconfig/autoconfig.cfg
sudo install -Dm644 "$src/defaults/pref/autoconfig.js" /etc/zen-autoconfig/autoconfig.js
sudo install -Dm644 "$src/zen-autoconfig.hook" /etc/pacman.d/hooks/zen-autoconfig.hook
sudo install -Dm644 "$src/autoconfig.cfg" "$app/autoconfig.cfg"
sudo install -Dm644 "$src/defaults/pref/autoconfig.js" "$app/defaults/pref/autoconfig.js"
echo "installed; restart Zen"
