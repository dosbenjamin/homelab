# Evaluation-only fixture for modules/base.
#
# This is not a deployable host configuration: it exists only to force the
# NixOS module system to evaluate the base module and its expected settings.
{
  nixpkgs,
  system,
  module,
}:
let
  evaluated = nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      module
      {
        system.stateVersion = "26.11";

        boot.loader.grub.enable = false;

        fileSystems."/" = {
          device = "/dev/null";
          fsType = "ext4";
        };
      }
    ];
  };

  settings = evaluated.config.nix.settings;
in
assert builtins.elem "nix-command" settings.experimental-features;
assert builtins.elem "flakes" settings.experimental-features;
assert settings.auto-optimise-store;
assert builtins.elem "@wheel" settings.trusted-users;
assert evaluated.config.nix.gc.automatic;
evaluated
