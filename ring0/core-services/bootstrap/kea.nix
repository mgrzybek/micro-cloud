# DHCP server of the netboot network.
{ ... }:

let
  settings = builtins.fromJSON (builtins.readFile ./settings.json);
  matchboxUrl = "http://${settings.serverAddr}:8080";
in
{
  networking.firewall.interfaces.eth1.allowedUDPPorts = [ 67 ];

  services.kea.dhcp4 = {
    enable = true;

    settings = {
      valid-lifetime = 4000;
      renew-timer = 1000;
      rebind-timer = 2000;

      interfaces-config.interfaces = [ "eth1" ];

      lease-database = {
        type = "memfile";
        persist = true;
        name = "/var/lib/kea/dhcp4.leases";
      };

      client-classes = [
        {
          name = "XClient_iPXE";
          test = "substring(option[77].hex,0,4) == 'iPXE'";
          boot-file-name = "${matchboxUrl}/boot.ipxe";
        }
        {
          # UEFI HTTP boot, x86_64
          name = "HTTPClient";
          test = "option[93].hex == 0x0010";
          option-data = [
            {
              name = "vendor-class-identifier";
              data = "HTTPClient";
            }
          ];
          boot-file-name = "${matchboxUrl}/assets/ipxe.efi";
        }
      ];

      subnet4 = [
        {
          id = 1;
          subnet = settings.subnet;
          pools = [
            {
              pool = settings.dhcpPool;
              option-data = [
                {
                  name = "ntp-servers";
                  data = settings.ntpAddr;
                }
                {
                  name = "log-servers";
                  data = settings.logAddr;
                }
              ];
            }
          ];
          reservations = [ ];
        }
      ];
    };
  };
}
