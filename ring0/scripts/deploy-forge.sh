#! /usr/bin/env bash

set -euo pipefail

INSTANCE=forge

RING0_ROOT="$(find "$PWD" -type d -name ring0 | head -n1)"

################################################################################
# External libraries
# shellcheck source=/dev/null
source "$RING0_ROOT/scripts/common.sh"

################################################################################
# Functions
function main() {
	create_instance
}

function create_instance() {
	print_milestone "Deploying the forge"

	if ! incus list -f json | jq -e --arg name "$INSTANCE" '.[] | select(.name==$name)' >/dev/null 2>&1; then
		incus launch images:nixos/unstable "$INSTANCE" \
			-c security.nesting=true \
			-c limits.cpu.priority=3
	fi

	incus file push "$RING0_ROOT/core-services/$INSTANCE/configuration.nix" "$INSTANCE/etc/nixos/configuration.nix"
	incus file push "$RING0_ROOT/core-services/$INSTANCE/$INSTANCE.nix" "$INSTANCE/etc/nixos/$INSTANCE.nix"

	incus exec "$INSTANCE" -- bash <"$RING0_ROOT/core-services/$INSTANCE/nixos-$INSTANCE-cloud-init.sh"

	print_check "The forge instance is ready"
}

main "$@"
