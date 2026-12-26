{
  config,
  lib,
  ...
}:
{
  imports = [ ./big-buck-bunny-indexer.nix ];

  nixflix = {
    stateDir = "/var/lib/homelab-nixflix-acquisition-test";
    # This fixture uses fresh Arr defaults and leaves the shared Recyclarr state alone.
    recyclarr.enable = lib.mkForce false;
  };
}
