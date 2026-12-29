#! /usr/bin/env bash

function main() {
	set -e

	# shellcheck source=/dev/null
	source /etc/profile
	rebuild
}

function rebuild() {
	echo "#########################"
	echo "👷 Rebuilding the system"

	nixos-rebuild switch
}

main
