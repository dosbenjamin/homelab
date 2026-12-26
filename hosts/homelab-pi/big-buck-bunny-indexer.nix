{
  config,
  lib,
  pkgs,
  ...
}:
let
  definition = ../../tests/indexers/homelab-big-buck-bunny.yml;
  customDir = "${config.nixflix.prowlarr.dataDir}/Definitions/Custom";
in
{
  nixflix.prowlarr.config.indexers = [
    {
      name = "Homelab Big Buck Bunny";
    }
  ];

  systemd.services.prowlarr = {
    restartTriggers = [ definition ];
    preStart = ''
      ${pkgs.coreutils}/bin/install -Dm0644 ${definition} \
        ${lib.escapeShellArg "${customDir}/homelab-big-buck-bunny.yml"}
    '';
  };
}
