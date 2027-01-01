#! /usr/bin/env bash

set -euo pipefail

SETTINGS=/etc/nixos/settings.json
TALOS_ASSETS=/var/lib/matchbox/assets/talos

function main() {
	# /etc/profile reads variables that may be unset (e.g. XDG_STATE_HOME),
	# so `nounset` is relaxed only for the duration of the source.
	set +u
	# shellcheck source=/dev/null
	source /etc/profile
	set -u

	rebuild
	prepare_matchbox_talos
}

function rebuild() {
	echo "#########################"
	echo "👷 Rebuilding the system"

	nixos-rebuild switch
}

function prepare_matchbox_talos() {
	echo "#########################"
	echo "👷 Installing talos assets for matchbox"

	local factory_url factory_uuid version
	factory_url="$(jq -er .talos.factoryUrl "$SETTINGS")"
	factory_uuid="$(jq -er .talos.factoryUuid "$SETTINGS")"
	version="$(jq -er .talos.version "$SETTINGS")"

	# The factory may be given as a bare hostname
	if [[ "$factory_url" != *://* ]]; then
		factory_url="https://$factory_url"
	fi

	local wanted
	wanted="$(printf 'VERSION=%s\nFACTORY_UUID=%s' "$version" "$factory_uuid")"

	mkdir -p "$TALOS_ASSETS"

	if [[ ! -f "$TALOS_ASSETS/talos.conf" || "$(<"$TALOS_ASSETS/talos.conf")" != "$wanted" ]]; then
		rm -f "$TALOS_ASSETS/talos.conf" "$TALOS_ASSETS/kernel-amd64" "$TALOS_ASSETS/initramfs-amd64.xz"
	fi

	local file
	for file in kernel-amd64 initramfs-amd64.xz; do
		if [[ ! -f "$TALOS_ASSETS/$file" ]]; then
			# An interrupted download must not be mistaken for a complete asset
			curl -fsSL -o "$TALOS_ASSETS/$file.part" "$factory_url/image/$factory_uuid/$version/$file"
			mv "$TALOS_ASSETS/$file.part" "$TALOS_ASSETS/$file"
		fi
	done

	echo "$wanted" >"$TALOS_ASSETS/talos.conf"

	echo "✔ Checking files"
	find "$TALOS_ASSETS"
}

main
