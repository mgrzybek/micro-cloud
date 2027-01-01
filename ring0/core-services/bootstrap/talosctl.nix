{ pkgs, ... }:

{
  environment.systemPackages = [ pkgs.talosctl ];
}
