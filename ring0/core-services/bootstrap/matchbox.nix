# Matchbox: HTTP netboot service, with its iPXE and Talos default files.
#
# /var/lib/matchbox stays mutable: the ring0 and ring1 tasks push profiles,
# groups and assets into it using `incus file push`.
{ lib, pkgs, ... }:

let
  settings = builtins.fromJSON (builtins.readFile ./settings.json);
  port = 8080;
  dataDir = "/var/lib/matchbox";

  json = pkgs.formats.json { };

  talosProfile = json.generate "talos-profile.json" {
    id = "talos";
    name = "Talos Linux live instance";
    boot = {
      kernel = "/assets/talos/kernel-amd64";
      initrd = [ "/assets/talos/initramfs-amd64.xz" ];
      args = [
        "talos.platform=metal"
        # \${hostname} is expanded by iPXE, not by Nix.
        "talos.config=http://${settings.serverAddr}:${toString port}/assets/talos/\${hostname}.yaml"
        "console=tty0"
        "console=ttyS0"
        "init_on_alloc=1"
        "slab_nomerge"
        "pti=on"
        "consoleblank=0"
        "nvme_core.io_timeout=4294967295"
        "printk.devkmsg=on"
        "ima_template=ima-ng"
        "ima_appraise=fix"
        "ima_hash=sha512"
        "selinux=0"
      ];
    };
    ignition_id = "";
  };

  talosGroup = json.generate "talos-group.json" {
    id = "talos";
    name = "Talos Linux";
    profile = "talos";
    selector = { };
    metadata = { };
  };
in
{
  environment.systemPackages = [ pkgs.matchbox-server ];

  # Reached through eth1 by the netbooted machines and through eth0 by BOOTSTRAP_ENDPOINT.
  networking.firewall.allowedTCPPorts = [ port ];

  users.groups.matchbox = { };
  users.users.matchbox = {
    isSystemUser = true;
    group = "matchbox";
    home = dataDir;
  };

  # Matchbox only reads its data: root owns the files.
  systemd.tmpfiles.rules = [
    "d ${dataDir} 0755 root root -"
    "d ${dataDir}/groups 0755 root root -"
    "d ${dataDir}/ignition 0755 root root -"
    "d ${dataDir}/profiles 0755 root root -"
    "d ${dataDir}/assets 0755 root root -"
    "d ${dataDir}/assets/flatcar 0755 root root -"
    "d ${dataDir}/assets/talos 0755 root root -"
    "L+ ${dataDir}/assets/ipxe.efi - - - - ${pkgs.ipxe}/ipxe.efi"
    # Copied only when missing, so that the files pushed later are kept.
    "C ${dataDir}/profiles/talos.json 0644 root root - ${talosProfile}"
    "C ${dataDir}/groups/talos.json 0644 root root - ${talosGroup}"
  ];

  systemd.services.matchbox = {
    description = "Matchbox Server";
    documentation = [ "https://github.com/poseidon/matchbox" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];

    environment = {
      MATCHBOX_ADDRESS = "0.0.0.0:${toString port}";
      MATCHBOX_DATA_PATH = dataDir;
      MATCHBOX_ASSETS_PATH = "${dataDir}/assets";
    };

    serviceConfig = {
      User = "matchbox";
      Group = "matchbox";
      ExecStart = lib.getExe pkgs.matchbox-server;
      Restart = "on-failure";
      ProtectHome = true;
      ProtectSystem = "full";
    };
  };
}
