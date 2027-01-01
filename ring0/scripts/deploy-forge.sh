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
		incus launch images:nixos/26.11 "$INSTANCE" -c security.nesting=true
	fi

	# The Nix build sandbox requires kernel namespaces, hence nesting.
	# An existing instance must be restarted to take it into account.
	if [[ "$(incus config get "$INSTANCE" security.nesting)" != "true" ]]; then
		incus config set "$INSTANCE" security.nesting=true
		incus restart "$INSTANCE"
	fi

	# Applied on every run so that an existing instance converges to the same limits.
	# The forge shares the host with the management VM: keep CPU and memory bounded.
	local -a limits=(
		limits.cpu=1
		limits.cpu.priority=3
		limits.memory=3GiB
	)
	incus config set "$INSTANCE" "${limits[@]}"

	incus file push "$RING0_ROOT/core-services/$INSTANCE/configuration.nix" "$INSTANCE/etc/nixos/configuration.nix"
	incus file push "$RING0_ROOT/core-services/$INSTANCE/$INSTANCE.nix" "$INSTANCE/etc/nixos/$INSTANCE.nix"

	incus exec "$INSTANCE" -- bash <"$RING0_ROOT/core-services/$INSTANCE/nixos-$INSTANCE-cloud-init.sh"

	print_check "The forge instance is ready"
}

main "$@"
