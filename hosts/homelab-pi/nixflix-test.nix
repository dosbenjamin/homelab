let
  state = "/var/lib/homelab-nixflix-test";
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
    stateDir = state;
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

  services.qbittorrent.profileDir = "${state}/qbittorrent";
  services.bazarr = {
    enable = true;
    dataDir = "${state}/bazarr";
    openFirewall = false;
  };
  users.users.bazarr.extraGroups = [ "media" ];
}
