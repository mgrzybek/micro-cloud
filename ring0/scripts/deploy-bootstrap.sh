#! /usr/bin/env bash

set -euo pipefail

BUFFER="$(mktemp -d)"
INSTANCE=bootstrap
RING0_ROOT="$(find "$PWD" -type d -name ring0 | head -n1)"
PKI_ROOT=/var/lib/pki/files

cleanup() { rm -rf "${BUFFER}"; }
trap cleanup EXIT

################################################################################
# External libraries
# shellcheck source=/dev/null
source "$RING0_ROOT/scripts/common.sh"

################################################################################
# Testing variables
print_check "Checking variables"

if [[ -z "${BRIDGE_BOOTSTRAP_NAME:-}" ]]; then
	echo "BRIDGE_BOOTSTRAP_NAME must be defined"
	exit 1
else
	if ! incus network show "$BRIDGE_BOOTSTRAP_NAME" >/dev/null 2>&1; then
		echo "$BRIDGE_BOOTSTRAP_NAME not found. Please choose an existing bridge."
		incus network list
		exit 1
	fi
fi

if [[ -z "${BRIDGE_BOOTSTRAP_VLAN:-}" ]]; then
	echo "BRIDGE_BOOTSTRAP_VLAN must be defined"
	exit 1
fi

if [[ -z "${PHYS_IFACE:-}" ]]; then
	echo "PHYS_IFACE must be defined"
	exit 1
else
	if ! incus network show "$BRIDGE_BOOTSTRAP_NAME"; then
		echo "$BRIDGE_BOOTSTRAP_NAME not found. Please choose an existing interface."
		incus network list
		exit 1
	fi
fi

if [[ -z "${IFACE_BOOTSTRAP_IPADDR_CIDR:-}" ]]; then
	echo "IFACE_BOOTSTRAP_IPADDR_CIDR must be defined"
	exit 1
fi

if [[ -z "${TALOS_FACTORY_UUID:-}" ]]; then
	echo "TALOS_FACTORY_UUID must be defined"
	exit 1
fi

if [[ -z "${TALOS_VERSION:-}" ]]; then
	echo "TALOS_VERSION must be defined"
	exit 1
fi

if [[ -z "${TALOS_FACTORY_URL:-}" ]]; then
	echo "TALOS_FACTORY_URL must be defined"
	exit 1
fi

if [[ -z "${PKI_COUNTRY:-}" ]]; then
	echo "PKI_COUNTRY must be defined"
	exit 1
fi

if [[ -z "${PKI_LOCATION:-}" ]]; then
	echo "PKI_LOCATION must be defined"
	exit 1
fi

if [[ -z "${PKI_ORG:-}" ]]; then
	echo "PKI_ORG must be defined"
	exit 1
fi

if [[ -z "${PKI_ORG_UNIT:-}" ]]; then
	echo "PKI_ORG_UNIT must be defined"
	exit 1
fi

if [[ -z "${PKI_STATE:-}" ]]; then
	echo "PKI_STATE must be defined"
	exit 1
fi

################################################################################
# Functions
function main() {
	prepare
	create_instance
	push_csr
	create_certificates
	pull_certificates
	push_certificates

	configure_instance
}

function prepare() {
	print_milestone "Preparing"

	export TLD
	TLD="$(tailscale dns status | awk '/MagicDNS:/ {gsub(")","") ; print $NF}')"
	if [[ -z "$TLD" ]]; then
		echo "Error getting Tailscale's TLD"
		exit 1
	fi

	export SERVER_ADDR
	SERVER_ADDR="$(echo "$IFACE_BOOTSTRAP_IPADDR_CIDR" | awk -F/ '{print $1}')"

	local subnet
	subnet="$(network_address "$IFACE_BOOTSTRAP_IPADDR_CIDR")"

	mkdir -p "$RING0_ROOT/dist"
	jq -n \
		--arg serverAddr "$SERVER_ADDR" \
		--arg serverCidr "$IFACE_BOOTSTRAP_IPADDR_CIDR" \
		--arg subnet "$subnet" \
		--arg dhcpPool "${DHCP_POOL:-192.168.2.100 - 192.168.2.150}" \
		--arg tld "$TLD" \
		--arg factoryUrl "$TALOS_FACTORY_URL" \
		--arg factoryUuid "$TALOS_FACTORY_UUID" \
		--arg version "$TALOS_VERSION" \
		'{
			serverAddr: $serverAddr,
			serverCidr: $serverCidr,
			subnet: $subnet,
			dhcpPool: $dhcpPool,
			ntpAddr: $serverAddr,
			logAddr: $serverAddr,
			tld: $tld,
			talos: {factoryUrl: $factoryUrl, factoryUuid: $factoryUuid, version: $version}
		}' | tee "$RING0_ROOT/dist/$INSTANCE-settings.json"
}

# 192.168.2.2/24 -> 192.168.2.0/24
function network_address() {
	local addr=${1%/*}
	local prefix=${1#*/}
	local a b c d ip mask

	IFS=. read -r a b c d <<<"$addr"
	ip=$(((a << 24) | (b << 16) | (c << 8) | d))
	mask=$(((0xffffffff << (32 - prefix)) & 0xffffffff))
	ip=$((ip & mask))

	echo "$((ip >> 24 & 255)).$((ip >> 16 & 255)).$((ip >> 8 & 255)).$((ip & 255))/$prefix"
}

function create_instance() {
	# documentation: https://technicallyrambling.calmatlas.com/create-vlan-aware-incus-bridge-for-dhcp-passthrough/
	print_milestone "Creating networking"

	configure_bridge "$BRIDGE_BOOTSTRAP_NAME" "$PHYS_IFACE" "$BRIDGE_BOOTSTRAP_VLAN"

	print_milestone "Deploying on $INSTANCE instance"

	if incus list -f json | jq -e --arg name "$INSTANCE" '.[] | select(.name==$name)' >/dev/null 2>&1; then
		check_instance_os
	else
		incus launch images:nixos/26.11 "$INSTANCE" -c security.nesting=true
	fi

	# The Nix build sandbox requires kernel namespaces, hence nesting.
	# An existing instance must be restarted to take it into account.
	if [[ "$(incus config get "$INSTANCE" security.nesting)" != "true" ]]; then
		incus config set "$INSTANCE" security.nesting=true
		incus restart "$INSTANCE"
	fi

	# The address of eth1 is set by NixOS (configuration.nix)
	if ! incus config device get "$INSTANCE" eth1 network >/dev/null 2>&1; then
		incus config device add "$INSTANCE" eth1 nic "network=$BRIDGE_BOOTSTRAP_NAME"
	fi

	wait_for_network
}

function wait_for_network() {
	local _

	for _ in {1..30}; do
		if incus exec "$INSTANCE" -- getent hosts cache.nixos.org >/dev/null 2>&1; then
			return 0
		fi
		sleep 2
	done

	echo "$INSTANCE cannot resolve cache.nixos.org" >&2
	return 1
}

function check_instance_os() {
	local os
	os="$(incus config get "$INSTANCE" image.os | tr '[:upper:]' '[:lower:]')"

	if [[ "$os" != "nixos" ]]; then
		cat >&2 <<EOF
The existing $INSTANCE instance does not run NixOS (image.os: ${os:-unknown}).
Save its data and move it away before running this task again:

  incus file pull -r $INSTANCE/var/lib/matchbox <backup directory>
  incus stop $INSTANCE
  incus rename $INSTANCE netboot-debian
EOF
		exit 1
	fi
}

function configure_instance() {
	print_milestone "Configuring instance"

	local src="$RING0_ROOT/core-services/$INSTANCE"
	local file

	incus file push "$RING0_ROOT/dist/$INSTANCE-settings.json" "$INSTANCE/etc/nixos/settings.json"
	for file in "$src"/*.nix; do
		incus file push "$file" "$INSTANCE/etc/nixos/$(basename "$file")"
	done

	incus exec "$INSTANCE" -- bash <"$src/nixos-$INSTANCE-cloud-init.sh"
	incus exec "$INSTANCE" -- bash <"$src/update-flatcar-repo.sh"

	print_check "The $INSTANCE instance is ready"
}

function push_csr() {
	local CSR="$INSTANCE.$TLD-csr.json"

	cat <<EOF >"$BUFFER/$CSR"
{
  "CN": "$INSTANCE.$TLD",
  "hosts": [
    "$INSTANCE",
    "matchbox",
    "$SERVER_ADDR"
  ],
  "names": [
    {
      "C": "$PKI_COUNTRY",
      "L": "$PKI_LOCATION",
      "O": "$PKI_ORG",
      "OU": "$PKI_ORG_UNIT",
      "ST": "$PKI_STATE"
    }
  ]
}
EOF

	incus file push "$BUFFER/$CSR" "pki/$PKI_ROOT/certificates/$CSR"
	rm -f "$BUFFER/$CSR"
}

function create_certificates() {
	print_milestone "Creating certificates"

	echo "$PKI_ROOT/../create-certificates.sh" | incus exec pki -- bash
}

function pull_certificates() {
	print_milestone "Pulling files"

	incus file pull "pki/$PKI_ROOT/certificates/$INSTANCE.$TLD.pem" "$BUFFER/"
	incus file pull "pki/$PKI_ROOT/certificates/$INSTANCE.$TLD-key.pem" "$BUFFER/"
}

function push_certificates() {
	print_milestone "Pushing files"

	echo "mkdir -p /etc/matchbox/ssl" | incus exec bootstrap -- bash
	incus file push "$BUFFER/$INSTANCE.$TLD.pem" bootstrap/etc/matchbox/ssl/server.crt
	incus file push "$BUFFER/$INSTANCE.$TLD-key.pem" bootstrap/etc/matchbox/ssl/server.key

	print_check "Checking files"
	echo "find /etc/matchbox/ssl" | incus exec bootstrap -- bash
}

main "$@"
