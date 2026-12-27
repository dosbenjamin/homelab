{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  dataRoot = "/srv/homelab-media";
  mountUnit = "${utils.escapeSystemdPath dataRoot}.mount";
  inherit (config.nixflix) mediaDir downloadsDir;
  inherit (config.nixflix.globals.libraryOwner) user group;
  mountDependency = {
    bindsTo = [ mountUnit ];
    after = [ mountUnit ];
  };
in
{
  imports = [
    ./backup.nix
    ./media-bot.nix
    ./media-diagnose.nix
    ./monitoring.nix
    ./notifications.nix
  ];

  fileSystems.${dataRoot} = {
    device = "/dev/disk/by-uuid/2d046c36-2fa3-4c82-b50e-f76deb1e5294";
    fsType = "ext4";
    options = [
      "noauto"
      "nofail"
      "noatime"
      "x-systemd.device-bound"
      "x-systemd.device-timeout=10s"
    ];
  };

  # Global tmpfiles still prepares application state on the SD. The media
  # directories are initialized by a service that requires the USB mount.
  systemd.tmpfiles.settings = {
    "10-nixflix" = {
      ${mediaDir} = lib.mkForce { };
      ${downloadsDir} = lib.mkForce { };
    };
    "10-homelab-media" = lib.mkForce { };
  };

  systemd.services = {
    nixflix-setup-dirs = mountDependency // {
      script = lib.mkAfter ''
        set -eu
        ${pkgs.coreutils}/bin/install -d -o ${user} -g ${group} -m 0775 \
          ${lib.escapeShellArg mediaDir} ${lib.escapeShellArg downloadsDir}
        ${pkgs.coreutils}/bin/install -d -o ${user} -g ${group} -m 2775 \
          ${lib.escapeShellArg "${mediaDir}/movies"} ${lib.escapeShellArg "${mediaDir}/tv"}
      '';
    };
    jellyfin = mountDependency // {
      requires = [ "nixflix-setup-dirs.service" ];
    };
    jellyfin-libraries = mountDependency;
    # Every service that reads or writes the media tree must stay bound to
    # the USB mount so a missing disk cannot redirect writes to the SD.
    radarr = mountDependency;
    sonarr = mountDependency;
    qbittorrent = mountDependency;
    bazarr = mountDependency;
  };
}
