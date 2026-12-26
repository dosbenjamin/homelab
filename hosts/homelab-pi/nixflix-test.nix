{ config, lib, ... }:
let
  state = config.nixflix.stateDir;
  media = "${state}/media";
  credentials = "/run/homelab-nixflix-test";

  arr = name: {
    enable = true;
    config = {
      apiKey._secret = "${credentials}/${name}-key";
      hostConfig = {
        username = "admin";
        password._secret = "${credentials}/${name}-password";
      };
    };
  };
in
{
  nixflix = {
    enable = true;
    stateDir = lib.mkDefault "/var/lib/homelab-nixflix-test";
    mediaDir = media;
    downloadsDir = "${state}/downloads";
    nginx.enable = false;
    caddy.enable = false;

    radarr = arr "radarr" // {
      mediaDirs = [ "${media}/movies" ];
    };
    sonarr = arr "sonarr" // {
      mediaDirs = [ "${media}/tv" ];
    };
    prowlarr = arr "prowlarr";
    jellyfin = {
      enable = true;
      apiKey._secret = "${credentials}/jellyfin-key";
      users.admin = {
        password._secret = "${credentials}/jellyfin-password";
        policy.isAdministrator = true;
      };
    };
    seerr = {
      enable = true;
      apiKey._secret = "${credentials}/seerr-key";
    };
    recyclarr.enable = true;

    torrentClients.qbittorrent = {
      enable = true;
      password._secret = "${credentials}/qbittorrent-password";
      serverConfig.Preferences.WebUI = {
        Address = "127.0.0.1";
        LocalHostAuth = false;
      };
    };
  };

  # This helper reads SQLite and asks systemd to restart Jellyfin. The
  # Jellyfin service performs the database write under its own user.
  systemd.services.jellyfin-api-key.serviceConfig = {
    CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
    NoNewPrivileges = true;
    PrivateDevices = true;
    ProtectHome = true;
    ProtectSystem = "strict";
    RestrictAddressFamilies = [ "AF_UNIX" ];
    InaccessiblePaths = [
      "-/var/lib/sops-nix"
      "-/run/secrets"
      "-/run/secrets.d"
      "-/run/credentials"
    ];
  };

  # Jellyfin's library validation skips top-level roots while they are empty,
  # so the physical library folders never reach its database and a later
  # Radarr update cannot find an item to refresh. Keep a self-ignoring file in
  # each media root so the directories exist and scan normally.
  systemd.tmpfiles.settings."20-nixflix-library-placeholders" =
    lib.genAttrs [ "${media}/movies/.ignore" "${media}/tv/.ignore" ]
      (_: {
        f = {
          mode = "0644";
          inherit (config.nixflix.globals.libraryOwner) user group;
          argument = ".ignore";
        };
      });

  services.qbittorrent.profileDir = "${state}/qbittorrent";
  services.bazarr = {
    enable = true;
    dataDir = "${state}/bazarr";
    openFirewall = false;
  };
  users.users.bazarr.extraGroups = [ "media" ];
}
