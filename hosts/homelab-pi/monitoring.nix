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
  notifyDirectory = "/var/lib/homelab-notify";
  backupEnabled = builtins.pathExists ../../secrets/backup.json;
  telegramEnabled = builtins.pathExists ../../secrets/telegram.json;
  telegramSender = import ./telegram-sender.nix { inherit pkgs; };
  monitoringEnv = config.sops.templates."homelab-monitoring.env";

  healthCheck = pkgs.writeScriptBin "homelab-health-check" ''
    #!${pkgs.python3}/bin/python3
    import datetime
    import json
    import os
    import shutil
    import socket
    import subprocess
    import time
    import urllib.error
    import urllib.request
    from pathlib import Path

    STATUS_DIR = Path("${healthDirectory}")
    STATUS_FILE = STATUS_DIR / "status.json"
    SMART_CACHE = STATUS_DIR / "smart.json"
    NOTIFY_STATE = Path("${notifyDirectory}/state.json")
    NOTIFY_ENABLED = os.environ.get("HOMELAB_TELEGRAM_NOTIFY") == "1"
    NOTIFY_BOOT_GRACE_SECONDS = 420
    UPTIME_FILE = Path("/proc/uptime")
    BACKUP_MARKER = Path("/var/lib/homelab-backup/last-success")
    BACKUP_ENABLED = os.environ.get("HOMELAB_BACKUP_ENABLED") == "1"
    BACKUP_WARN_HOURS = 26.0
    BACKUP_ERROR_HOURS = 48.0
    MEDIA_ROOT = "/srv/homelab-media"
    SMART_DEVICE = "/dev/disk/by-id/ata-ST2000DM001-1CH164_Z1E66CLJ"
    SMART_TTL = 6 * 3600
    SMART_FAILURE_TTL = 600
    UNITS = [
        "cloudflared-homelab-pi.service",
        "sshd.service",
        "jellyfin-ready.target",
        "radarr-ready.target",
        "sonarr-ready.target",
        "prowlarr-ready.target",
        "qbittorrent-ready.target",
        "seerr-ready.target",
        "recyclarr-ready.target",
        "bazarr.service",
        "flaresolverr.service",
    ]
    ARR_HEALTH = [
        ("Radarr", "http://127.0.0.1:7878/api/v3/health", "HOMEPAGE_VAR_RADARR_API_KEY"),
        ("Sonarr", "http://127.0.0.1:8989/api/v3/health", "HOMEPAGE_VAR_SONARR_API_KEY"),
        ("Prowlarr", "http://127.0.0.1:9696/api/v1/health", "HOMEPAGE_VAR_PROWLLARR_API_KEY"),
    ]


    def add_issue(issues, severity, check, message):
        issues.append({"severity": severity, "check": check, "message": message})


    def run(args, timeout=10):
        try:
            return subprocess.run(
                args,
                capture_output=True,
                text=True,
                timeout=timeout,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            return None


    def http_get(url, headers=None, timeout=3):
        request = urllib.request.Request(url, headers=headers or {})
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                body = response.read(65536).decode("utf-8", "replace")
                return response.status, body
        except urllib.error.HTTPError as exc:
            return exc.code, ""
        except Exception:
            return None, ""


    def disk_percent(path):
        usage = shutil.disk_usage(path)
        return round((usage.used / usage.total) * 100.0, 1)


    def check_temperature(issues):
        try:
            raw = Path("/sys/class/thermal/thermal_zone0/temp").read_text().strip()
            value = round(int(raw) / 1000.0, 1)
        except Exception as exc:
            add_issue(issues, "warn", "temperature", "capteur indisponible: " + str(exc))
            return None

        if value >= 80.0:
            add_issue(issues, "error", "temperature", str(value) + " C (seuil critique 80 C)")
        elif value >= 70.0:
            add_issue(issues, "warn", "temperature", str(value) + " C (seuil d'alerte 70 C)")
        return value


    def check_disks(issues):
        root_pct = disk_percent("/")
        if root_pct >= 90.0:
            add_issue(issues, "error", "root-disk", "SD utilisee a " + str(root_pct) + " %")
        elif root_pct >= 80.0:
            add_issue(issues, "warn", "root-disk", "SD utilisee a " + str(root_pct) + " %")

        media_mounted = os.path.ismount(MEDIA_ROOT)
        media_pct = None
        if not media_mounted:
            add_issue(issues, "error", "media-mount", MEDIA_ROOT + " n'est pas monte")
        else:
            try:
                if os.stat(MEDIA_ROOT).st_dev == os.stat("/").st_dev:
                    add_issue(
                        issues,
                        "error",
                        "media-mount",
                        MEDIA_ROOT + " partage le systeme de fichiers de la SD",
                    )
                media_pct = disk_percent(MEDIA_ROOT)
                if media_pct >= 90.0:
                    add_issue(issues, "error", "media-disk", "USB utilise a " + str(media_pct) + " %")
                elif media_pct >= 80.0:
                    add_issue(issues, "warn", "media-disk", "USB utilise a " + str(media_pct) + " %")
            except OSError as exc:
                add_issue(issues, "error", "media-disk", "lecture de " + MEDIA_ROOT + " impossible: " + str(exc))
        return root_pct, media_pct, media_mounted


    def check_smart(issues):
        try:
            if SMART_CACHE.exists():
                cached = json.loads(SMART_CACHE.read_text())
                ttl = SMART_TTL if cached.get("ok") else SMART_FAILURE_TTL
                if time.time() - float(cached.get("timestamp", 0)) < ttl:
                    ok = cached.get("ok")
                    detail = cached.get("detail", "")
                    if ok is True:
                        return
                    add_issue(issues, "error", "smart", detail or "SMART en echec")
                    return
        except Exception:
            pass

        result = run(["smartctl", "--json=o", "-H", SMART_DEVICE])
        ok = False
        detail = "smartctl indisponible"
        if result is not None:
            try:
                payload = json.loads(result.stdout or "")
                passed = (payload.get("smart_status") or {}).get("passed")
                if passed is True:
                    ok = True
                    detail = "SMART PASSED"
                elif passed is False:
                    detail = "SMART FAILED"
                else:
                    detail = "statut SMART indisponible"
            except Exception:
                detail = "sortie smartctl illisible"
                if (result.stderr or "").strip():
                    detail += ": " + (result.stderr.strip().splitlines()[-1])

        try:
            SMART_CACHE.write_text(
                json.dumps({"timestamp": time.time(), "ok": ok, "detail": detail})
            )
        except OSError:
            pass
        if not ok:
            add_issue(issues, "error", "smart", detail)


    def check_services(issues):
        failed = []
        result = run(["systemctl", "--failed", "--no-legend", "--plain"])
        if result is None:
            add_issue(issues, "error", "systemd", "systemctl indisponible")
        elif result.returncode == 0:
            for line in result.stdout.splitlines():
                fields = line.split()
                if fields and fields[0] in ("●", "*", "×"):
                    fields = fields[1:]
                if fields:
                    failed.append(fields[0])
        if failed:
            add_issue(issues, "error", "systemd", "unites en echec: " + ", ".join(sorted(set(failed))))

        for unit in UNITS:
            result = run(["systemctl", "is-active", unit])
            state = "unknown"
            if result is not None:
                state = (result.stdout or result.stderr or "unknown").strip()
            if state != "active":
                add_issue(issues, "error", "service", unit + ": " + state)


    def check_http_services(issues):
        code, _ = http_get("http://127.0.0.1:8096/health")
        if code != 200:
            add_issue(issues, "error", "jellyfin", "healthcheck HTTP " + str(code or "injoignable"))

        code, _ = http_get("http://${webAddress}:5055/api/v1/status")
        if code != 200:
            add_issue(issues, "error", "seerr", "API statut HTTP " + str(code or "injoignable"))

        code, _ = http_get("http://127.0.0.1:8282/")
        if code != 200:
            add_issue(issues, "error", "qbittorrent", "interface HTTP " + str(code or "injoignable"))

        bazarr_key = os.environ.get("HOMEPAGE_VAR_BAZARR_API_KEY", "")
        if not bazarr_key:
            add_issue(issues, "error", "bazarr", "cle API Bazarr absente")
        else:
            code, _ = http_get(
                "http://127.0.0.1:6767/api/system/status",
                {"X-API-KEY": bazarr_key},
            )
            if code != 200:
                add_issue(issues, "error", "bazarr", "API statut HTTP " + str(code or "injoignable"))

        for name, url, env_name in ARR_HEALTH:
            key = os.environ.get(env_name, "")
            if not key:
                add_issue(issues, "error", name.lower(), "cle API absente")
                continue
            code, body = http_get(url, {"X-Api-Key": key})
            if code != 200:
                add_issue(
                    issues,
                    "error",
                    name.lower(),
                    "API sante HTTP " + str(code or "injoignable"),
                )
                continue
            try:
                items = json.loads(body)
            except Exception:
                add_issue(issues, "error", name.lower(), "reponse de sante invalide")
                continue
            if not isinstance(items, list):
                add_issue(issues, "error", name.lower(), "reponse de sante inattendue")
                continue
            for item in items:
                if not isinstance(item, dict):
                    continue
                source = str(item.get("source", "")).strip()
                severity = "error" if str(item.get("type", "warning")).lower() == "error" else "warn"
                if source in ("UpdateCheck", "ServerSideNotificationService"):
                    severity = "warn"
                message = str(item.get("message", "")).strip()
                text = (source + ": " + message) if source else message
                if text:
                    add_issue(issues, severity, name.lower(), text)


    def check_backup(issues):
        if not BACKUP_ENABLED:
            add_issue(issues, "warn", "backup", "sauvegarde Restic non configuree")
            return "desactivee"
        if not BACKUP_MARKER.exists():
            add_issue(issues, "error", "backup", "aucune sauvegarde reussie")
            return "jamais"
        try:
            stamp = float(BACKUP_MARKER.read_text().strip())
        except Exception:
            stamp = BACKUP_MARKER.stat().st_mtime
        age_hours = max(0.0, (time.time() - stamp) / 3600.0)
        label = format(age_hours, ".1f") + " h"
        if age_hours >= BACKUP_ERROR_HOURS:
            add_issue(issues, "error", "backup", "derniere sauvegarde il y a " + label)
        elif age_hours >= BACKUP_WARN_HOURS:
            add_issue(issues, "warn", "backup", "derniere sauvegarde il y a " + label)
        return label


    def send_telegram(message):
        sender = os.environ.get("HOMELAB_TELEGRAM_SEND", "")
        if not sender:
            print("homelab-health: telegram sender missing")
            return False
        try:
            result = subprocess.run(
                [sender],
                input=message,
                text=True,
                capture_output=True,
                timeout=20,
                check=False,
            )
        except Exception as exc:
            print("homelab-health: telegram send failed: " + str(exc))
            return False
        if result.returncode != 0:
            detail = (result.stderr or "").strip().splitlines()
            print(
                "homelab-health: telegram send failed: "
                + (detail[-1] if detail else "exit " + str(result.returncode))
            )
            return False
        return True


    def load_notification_errors():
        try:
            data = json.loads(NOTIFY_STATE.read_text())
            errors = data.get("errors", [])
            if isinstance(errors, list):
                return sorted(set(str(item) for item in errors))
        except Exception:
            pass
        return []


    def save_notification_errors(errors):
        try:
            NOTIFY_STATE.parent.mkdir(parents=True, exist_ok=True)
            temporary = NOTIFY_STATE.with_suffix(".tmp")
            temporary.write_text(
                json.dumps(
                    {
                        "errors": sorted(errors),
                        "updated_at": datetime.datetime.now(datetime.timezone.utc).isoformat(
                            timespec="seconds"
                        ),
                    },
                    indent=2,
                    sort_keys=True,
                )
                + "\n"
            )
            os.chmod(temporary, 0o600)
            os.replace(temporary, NOTIFY_STATE)
        except OSError as exc:
            print("homelab-health: notification state write failed: " + str(exc))


    def notify_errors(payload, issues):
        if not NOTIFY_ENABLED:
            return
        try:
            uptime = float(UPTIME_FILE.read_text().split()[0])
        except Exception:
            uptime = None
        if uptime is not None and uptime < NOTIFY_BOOT_GRACE_SECONDS:
            return
        current = sorted(
            set(
                issue["check"] + ": " + issue["message"]
                for issue in issues
                if issue["severity"] == "error"
            )
        )
        previous = load_notification_errors()
        if current == previous:
            return
        new_errors = sorted(set(current) - set(previous))
        resolved = sorted(set(previous) - set(current))
        hostname = socket.gethostname()
        stamp = datetime.datetime.now().astimezone().strftime("%Y-%m-%d %H:%M %Z")
        if not current and previous:
            message = (
                "["
                + hostname
                + "] ERREUR RESOLUE ("
                + stamp
                + ")\nAucune erreur en cours ("
                + str(payload["warnings"])
                + " avertissements restants).\nDashboard : http://10.201.0.2:3000\n"
            )
            if send_telegram(message):
                save_notification_errors([])
            return
        if not new_errors:
            lines = ["[" + hostname + "] ERREUR RESOLUE PARTIELLEMENT (" + stamp + ")"]
            lines.append("Problemes resolus :")
            lines.extend("- " + item for item in resolved)
            lines.append("Erreurs en cours (" + str(len(current)) + ") :")
            lines.extend("- " + item for item in current)
            lines.append("Dashboard : http://10.201.0.2:3000")
            if send_telegram("\n".join(lines) + "\n"):
                save_notification_errors(current)
            return
        lines = ["[" + hostname + "] ERREUR (" + stamp + ")"]
        if new_errors == current and not resolved:
            lines.append("Erreurs en cours (" + str(len(current)) + ") :")
            lines.extend("- " + item for item in current)
        else:
            if new_errors:
                lines.append("Nouveaux problemes :")
                lines.extend("- " + item for item in new_errors)
            if resolved:
                lines.append("Resolus :")
                lines.extend("- " + item for item in resolved)
            lines.append("Erreurs en cours (" + str(len(current)) + ") :")
            lines.extend("- " + item for item in current)
        lines.append("Dashboard : http://10.201.0.2:3000")
        if send_telegram("\n".join(lines) + "\n"):
            save_notification_errors(current)


    def main():
        issues = []
        temperature = check_temperature(issues)
        root_pct, media_pct, media_mounted = check_disks(issues)
        check_smart(issues)
        check_services(issues)
        check_http_services(issues)
        backup = check_backup(issues)

        errors = sum(1 for issue in issues if issue["severity"] == "error")
        warnings = sum(1 for issue in issues if issue["severity"] == "warn")
        status = "error" if errors else "warn" if warnings else "ok"
        status_label = {"ok": "OK", "warn": "ATTENTION", "error": "ERREUR"}[status]

        payload = {
            "status": status,
            "status_label": status_label,
            "issues": len(issues),
            "errors": errors,
            "warnings": warnings,
            "temperature_c": temperature,
            "temperature": (format(temperature, ".1f") + " C") if temperature is not None else "n/a",
            "root_disk_pct": root_pct,
            "root_disk": format(root_pct, ".1f") + " %",
            "media_mounted": media_mounted,
            "media_disk_pct": media_pct,
            "media_disk": (format(media_pct, ".1f") + " %") if media_pct is not None else "absent",
            "backup": backup,
            "checked_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "details": issues,
        }

        STATUS_DIR.mkdir(parents=True, exist_ok=True)
        temporary = STATUS_FILE.with_suffix(".tmp")
        temporary.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n")
        os.chmod(temporary, 0o644)
        os.replace(temporary, STATUS_FILE)
        print("homelab-health: " + status + " (" + str(errors) + " erreurs, " + str(warnings) + " avertissements)")
        try:
            notify_errors(payload, issues)
        except Exception as exc:
            print("homelab-health: notification error: " + str(exc))


    if __name__ == "__main__":
        main()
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
    ${healthDirectory} = {
      d = {
        mode = "0755";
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
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ReadWritePaths = [ healthDirectory ] ++ lib.optional telegramEnabled notifyDirectory;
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
