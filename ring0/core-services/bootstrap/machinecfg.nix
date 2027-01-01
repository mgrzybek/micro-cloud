# machinecfg CLI. The upstream default.nix only exposes OCI images and requires
# buildGo125Module, which nixpkgs 26.11 does not provide anymore.
{ pkgs, ... }:

let
  rev = "a932cb8b7e5bb97138ac1dcbc86bbcdb805b7965";

  machinecfg = pkgs.buildGoModule {
    pname = "machinecfg";
    version = "unstable-${builtins.substring 0 7 rev}";

    src = builtins.fetchTarball "https://github.com/mgrzybek/machinecfg/archive/${rev}.tar.gz";

    vendorHash = "sha256-1N/Tvj4VUhpFK+hZCKi30xk2CoGHkpF40Pt5b3nxQq0=";

    subPackages = [ "cli/machinecfg" ];

    ldflags = [
      "-s"
      "-w"
    ];
  };
in
{
  environment.systemPackages = [ machinecfg ];
}
