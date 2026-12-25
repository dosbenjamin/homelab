# Base configuration shared by every homelab host.
#
# Keep this module independent of hardware, identity and network details.
{ lib, ... }:
{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;

    # Administrators can deploy closures to the host with nix-copy-closure.
    trusted-users = [ "@wheel" ];
  };

  nix.gc = {
    automatic = true;
    dates = lib.mkDefault "weekly";
    options = lib.mkDefault "--delete-older-than 14d";
  };
}
