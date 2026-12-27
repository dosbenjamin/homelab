{
  config,
  lib,
  pkgs,
  ...
}:
let
  secretsFile = ../../secrets/media-bot.json;
  botEnabled = builtins.pathExists secretsFile;
  botScript = pkgs.writeScriptBin "homelab-media-bot" ''
    #!${pkgs.python3}/bin/python3
    ${builtins.readFile ./media-bot.py}
  '';
in
{
  config = lib.mkMerge [
    {
      # Keep the command available for local --once diagnostics even before the
      # dedicated bot secret is provisioned; the service itself is gated below.
      environment.systemPackages = [ botScript ];
    }
    (lib.mkIf botEnabled {
      sops.secrets = {
        homelab-media-bot-token = {
          sopsFile = secretsFile;
          key = "bot-token";
        };
        homelab-media-bot-chat-id = {
          sopsFile = secretsFile;
          key = "chat-id";
        };
      };

      sops.templates."homelab-media-bot.env" = {
        content = ''
          TELEGRAM_BOT_TOKEN=${config.sops.placeholder.homelab-media-bot-token}
          TELEGRAM_CHAT_ID=${config.sops.placeholder.homelab-media-bot-chat-id}
          SEERR_API_KEY=${config.sops.placeholder.media-seerr-api}
          PROWLARR_API_KEY=${config.sops.placeholder.media-prowlarr-api}
          RADARR_API_KEY=${config.sops.placeholder.media-radarr-api}
          SONARR_API_KEY=${config.sops.placeholder.media-sonarr-api}
          QBITTORRENT_PASSWORD=${config.sops.placeholder.media-qbittorrent-password}
        '';
        mode = "0400";
        restartUnits = [ "homelab-media-bot.service" ];
      };

      systemd.services.homelab-media-bot = {
        description = "Deterministic Telegram media request bot";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          ExecStart = "${botScript}/bin/homelab-media-bot";
          EnvironmentFile = config.sops.templates."homelab-media-bot.env".path;
          Restart = "on-failure";
          RestartSec = "10s";
          DynamicUser = true;
          StateDirectory = "homelab-media-bot";
          StateDirectoryMode = "0700";
          PrivateTmp = true;
          ProtectHome = true;
          ProtectSystem = "strict";
          NoNewPrivileges = true;
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_UNIX"
          ];
        };
      };
    })
  ];
}
