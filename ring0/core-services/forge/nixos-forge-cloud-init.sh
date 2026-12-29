#! /usr/bin/env bash

set -euo pipefail

function main() {
	# /etc/profile reads variables that may be unset (e.g. XDG_STATE_HOME),
	# so `nounset` is relaxed only for the duration of the source.
	set +u
	# shellcheck source=/dev/null
	source /etc/profile
	set -u

	rebuild
}

function rebuild() {
	echo "#########################"
	echo "👷 Rebuilding the system"

	nixos-rebuild switch
}

main
