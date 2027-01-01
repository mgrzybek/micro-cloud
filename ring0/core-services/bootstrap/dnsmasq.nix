# DNS forwarder of the netboot network (DHCP is served by kea).
{ ... }:

let
  settings = builtins.fromJSON (builtins.readFile ./settings.json);
in
{
  networking.firewall.interfaces.eth1 = {
    allowedTCPPorts = [ 53 ];
    allowedUDPPorts = [ 53 ];
  };

  services.dnsmasq = {
    enable = true;

    # The instance itself keeps using systemd-resolved.
    resolveLocalQueries = false;

    settings = {
      interface = "eth1";
      no-dhcp-interface = "eth1";
      bind-interfaces = true;
      domain-needed = true;
      bogus-priv = true;

      server = [
        # Tailscale MagicDNS (100.100.100.100) is unreachable from this container.
        # The systemd-resolved stub forwards to the Incus DNS learnt on eth0,
        # which relies on the headnode to resolve the tailnet names.
        "/${settings.tld}/127.0.0.53"
        "1.1.1.1"
        "8.8.8.8"
      ];
    };
  };

  # bind-interfaces requires eth1 to be configured before dnsmasq starts.
  systemd.services.dnsmasq = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
  };
}
