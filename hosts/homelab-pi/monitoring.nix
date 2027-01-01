{
  config,
  lib,
  pkgs,
  ...
}:
let
  webAddress = "10.201.0.2";
  homepagePort = 3000;
  healthHttpPort = 8099;
  healthDirectory = "/run/homelab-health";
  healthStateDirectory = "/var/lib/homelab-health";
  backupEnabled = builtins.pathExists ../../secrets/backup.json;
  telegramEnabled = builtins.pathExists ../../secrets/telegram.json;
  telegramSender = import ./telegram-sender.nix { inherit pkgs; };
  monitoringEnv = config.sops.templates."homelab-monitoring.env";

  healthCheck = pkgs.writeScriptBin "homelab-health-check" ''
    #!${pkgs.python3}/bin/python3
    ${builtins.readFile ./health-check.py}
  '';

  healthHttp = pkgs.writeScriptBin "homelab-health-http" ''
    #!${pkgs.python3}/bin/python3
    import json
    import time
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    from pathlib import Path

    STATUS_FILE = Path("${healthDirectory}/status.json")


    def healthy():
        try:
            if time.time() - STATUS_FILE.stat().st_mtime > 300:
                return False
            data = json.loads(STATUS_FILE.read_text())
            return data.get("status") in ("ok", "warn")
        except Exception:
            return False


    class Handler(BaseHTTPRequestHandler):
        def send_body(self, code, content_type, body, head_only=False):
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if not head_only:
                self.wfile.write(body)

        def do_HEAD(self):
            path = self.path.split("?")[0]
            if path == "/health":
                self.send_body(
                    200 if healthy() else 503,
                    "text/plain",
                    b"ok\n",
                    head_only=True,
                )
            elif path == "/status.json":
                try:
                    body = STATUS_FILE.read_bytes()
                except OSError:
                    body = b"{}\n"
                self.send_body(200, "application/json", body, head_only=True)
            else:
                self.send_body(404, "text/plain", b"not found\n", head_only=True)

        def do_GET(self):
            path = self.path.split("?")[0]
            if path == "/health":
                ok = healthy()
                self.send_body(
                    200 if ok else 503,
                    "text/plain",
                    b"ok\n" if ok else b"unhealthy\n",
                )
            elif path == "/status.json":
                try:
                    body = STATUS_FILE.read_bytes()
                    self.send_body(200, "application/json", body)
                except OSError:
                    self.send_body(503, "application/json", b'{"status":"unavailable"}\n')
            else:
                self.send_body(404, "text/plain", b"not found\n")

        def log_message(self, fmt, *args):
            return


    ThreadingHTTPServer(("127.0.0.1", ${toString healthHttpPort}), Handler).serve_forever()
  '';
in
{
  sops.templates."homelab-monitoring.env" = {
    content = ''
      HOMEPAGE_VAR_JELLYFIN_API_KEY=${config.sops.placeholder.media-jellyfin-api}
      HOMEPAGE_VAR_RADARR_API_KEY=${config.sops.placeholder.media-radarr-api}
      HOMEPAGE_VAR_SONARR_API_KEY=${config.sops.placeholder.media-sonarr-api}
      HOMEPAGE_VAR_PROWLLARR_API_KEY=${config.sops.placeholder.media-prowlarr-api}
      HOMEPAGE_VAR_BAZARR_API_KEY=${config.sops.placeholder.media-bazarr-api}
      HOMEPAGE_VAR_SEERR_API_KEY=${config.sops.placeholder.media-seerr-api}
      HOMEPAGE_VAR_QBITTORRENT_PASSWORD=${config.sops.placeholder.media-qbittorrent-password}
    '';
    mode = "0400";
    restartUnits = [ "homepage-dashboard.service" ];
  };

  systemd.tmpfiles.settings."20-homelab-health" = {
    ${healthStateDirectory} = {
      d = {
        mode = "0750";
        user = "root";
        group = "root";
      };
    };
    "/var/lib/homelab-backup" = {
      d = {
        mode = "0700";
        user = "root";
        group = "root";
      };
    };
  };

  services.homepage-dashboard = {
    enable = true;
    listenPort = homepagePort;
    allowedHosts = "${webAddress}:${toString homepagePort},127.0.0.1:${toString homepagePort},localhost:${toString homepagePort}";
    environmentFiles = [ monitoringEnv.path ];
    settings = {
      title = "Homelab Pi";
      description = "Media stack, Pi health and backups";
      theme = "dark";
      color = "slate";
      target = "_blank";
      statusStyle = "dot";
      hideVersion = true;
      disableUpdateCheck = true;
      disableIndexing = true;
      language = "fr";
      layout = {
        "Média" = {
          style = "row";
          columns = 4;
        };
        "Système" = {
          style = "row";
          columns = 4;
        };
      };
    };
    widgets = [
      {
        resources = {
          label = "Ressources";
          cpu = true;
          memory = true;
          cputemp = true;
          tempmin = 40;
          tempmax = 85;
          uptime = true;
          units = "metric";
          refresh = 10000;
        };
      }
      {
        resources = {
          label = "Stockage";
          disk = [
            "/"
            "/srv/homelab-media"
          ];
          expanded = true;
          refresh = 30000;
        };
      }
    ];
    services = [
      {
        "Média" = [
          {
            "Jellyfin" = {
              icon = "jellyfin.png";
              href = "http://${webAddress}:8096";
              description = "Serveur multimédia";
              siteMonitor = "http://127.0.0.1:8096/health";
              widget = {
                type = "jellyfin";
                url = "http://127.0.0.1:8096";
                key = "{{HOMEPAGE_VAR_JELLYFIN_API_KEY}}";
                version = 2;
                enableBlocks = true;
                enableNowPlaying = true;
                enableMediaControl = false;
              };
            };
          }
          {
            "Seerr" = {
              icon = "seerr.png";
              href = "http://${webAddress}:5055";
              description = "Demandes de médias";
              siteMonitor = "http://${webAddress}:5055/api/v1/status";
              widget = {
                type = "seerr";
                url = "http://${webAddress}:5055";
                key = "{{HOMEPAGE_VAR_SEERR_API_KEY}}";
                fields = [
                  "pending"
                  "processing"
                  "available"
                ];
              };
            };
          }
          {
            "Radarr" = {
              icon = "radarr.png";
              description = "Films";
              siteMonitor = "http://127.0.0.1:7878/ping";
              widget = {
                type = "radarr";
                url = "http://127.0.0.1:7878";
                key = "{{HOMEPAGE_VAR_RADARR_API_KEY}}";
                enableQueue = true;
              };
            };
          }
          {
            "Sonarr" = {
              icon = "sonarr.png";
              description = "Séries";
              siteMonitor = "http://127.0.0.1:8989/ping";
              widget = {
                type = "sonarr";
                url = "http://127.0.0.1:8989";
                key = "{{HOMEPAGE_VAR_SONARR_API_KEY}}";
                enableQueue = true;
              };
            };
          }
          {
            "Prowlarr" = {
              icon = "prowlarr.png";
              description = "Indexeurs";
              siteMonitor = "http://127.0.0.1:9696/ping";
              widget = {
                type = "prowlarr";
                url = "http://127.0.0.1:9696";
                key = "{{HOMEPAGE_VAR_PROWLLARR_API_KEY}}";
              };
            };
          }
          {
            "Bazarr" = {
              icon = "bazarr.png";
              description = "Sous-titres";
              siteMonitor = "http://127.0.0.1:6767/";
              widget = {
                type = "bazarr";
                url = "http://127.0.0.1:6767";
                key = "{{HOMEPAGE_VAR_BAZARR_API_KEY}}";
              };
            };
          }
          {
            "qBittorrent" = {
              icon = "qbittorrent.png";
              description = "Téléchargements";
              siteMonitor = "http://127.0.0.1:8282/";
              widget = {
                type = "qbittorrent";
                url = "http://127.0.0.1:8282";
                username = "admin";
                password = "{{HOMEPAGE_VAR_QBITTORRENT_PASSWORD}}";
                fields = [
                  "download"
                  "leech"
                  "seed"
                  "complete"
                ];
                enableLeechProgress = true;
                enableLeechSize = true;
              };
            };
          }
        ];
      }
      {
        "Système" = [
          {
            "Santé du Pi" = {
              icon = "mdi-heart-pulse";
              siteMonitor = "http://127.0.0.1:${toString healthHttpPort}/health";
              widget = {
                type = "customapi";
                url = "http://127.0.0.1:${toString healthHttpPort}/status.json";
                refreshInterval = 30000;
                mappings = [
                  {
                    field = "status_label";
                    label = "État";
                  }
                  {
                    field = "issues";
                    label = "Problèmes";
                  }
                  {
                    field = "temperature";
                    label = "Temp.";
                  }
                  {
                    field = "root_disk";
                    label = "SD";
                  }
                  {
                    field = "media_disk";
                    label = "USB";
                  }
                  {
                    field = "backup";
                    label = "Sauvegarde";
                  }
                ];
              };
            };
          }
        ];
      }
    ];
  };

  # Homepage is exposed on the existing WARP web address. Insert the accept
  # rules after the generic drop rule so the rule order stays deterministic.
  networking.firewall.extraCommands = lib.mkAfter ''
    iptables -I nixos-fw 1 -i lo -d ${webAddress} -p tcp --sport ${toString homepagePort} -m conntrack --ctstate ESTABLISHED -j ACCEPT
    iptables -I nixos-fw 1 -i lo -d ${webAddress} -p tcp --dport ${toString homepagePort} -j ACCEPT
  '';

  systemd.services.homepage-dashboard = {
    after = [ "network-addresses-lo.service" ];
    requires = [ "network-addresses-lo.service" ];
  };

  systemd.services.homelab-health = {
    description = "Collect lightweight Pi and media stack health checks";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [
      config.systemd.package
      pkgs.coreutils
      pkgs.smartmontools
      pkgs.util-linux
    ];
    environment = {
      HOMELAB_BACKUP_ENABLED = if backupEnabled then "1" else "0";
      HOMELAB_TELEGRAM_NOTIFY = if telegramEnabled then "1" else "0";
      HOMELAB_TELEGRAM_SEND = "${telegramSender}/bin/homelab-telegram-send";
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${healthCheck}/bin/homelab-health-check";
      EnvironmentFile = [
        monitoringEnv.path
      ]
      ++ lib.optional telegramEnabled config.sops.templates."homelab-telegram.env".path;
      TimeoutStartSec = "90s";
      RuntimeDirectory = "homelab-health";
      RuntimeDirectoryMode = "0755";
      StateDirectory = [ "homelab-health" ] ++ lib.optional telegramEnabled "homelab-notify";
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      RestrictAddressFamilies = [
        "AF_INET"
        "AF_INET6"
        "AF_UNIX"
      ];
      NoNewPrivileges = true;
    };
  };

  systemd.timers.homelab-health = {
    description = "Run Pi and media stack health checks every minute";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "30s";
      OnCalendar = "*:0/1";
      AccuracySec = "10s";
      Persistent = false;
      Unit = "homelab-health.service";
    };
  };

  systemd.services.homelab-health-http = {
    description = "Expose local Homelab health status for Homepage";
    after = [ "network.target" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${healthHttp}/bin/homelab-health-http";
      Restart = "on-failure";
      DynamicUser = true;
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
}
