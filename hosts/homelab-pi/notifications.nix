{
  config,
  lib,
  pkgs,
  ...
}:
let
  telegramSecretsFile = ../../secrets/telegram.json;
  telegramEnabled = builtins.pathExists telegramSecretsFile;
  backupEnabled = builtins.pathExists ../../secrets/backup.json;
  telegramSender = import ./telegram-sender.nix { inherit pkgs; };
  notifyDirectory = "/var/lib/homelab-notify";

  backupFailureMessage = pkgs.writeShellScript "homelab-backup-failure-message" ''
    set -eu
    export PATH=${lib.makeBinPath [ pkgs.coreutils ]}
    hostname=$(cat /proc/sys/kernel/hostname)
    stamp=$(date '+%Y-%m-%d %H:%M %Z')
    printf '[%s] BACKUP FAILED (%s)\n' "$hostname" "$stamp"
    printf '%s\n' "The homelab-state Restic backup failed."
    printf '%s\n' "Check on the Pi: sudo journalctl -u restic-backups-homelab-state.service"
    printf '%s\n' "Dashboard: http://10.201.0.2:3000"
  '';

  testMessage = pkgs.writeShellScript "homelab-telegram-test-message" ''
    set -eu
    export PATH=${lib.makeBinPath [ pkgs.coreutils ]}
    hostname=$(cat /proc/sys/kernel/hostname)
    stamp=$(date '+%Y-%m-%d %H:%M %Z')
    printf '[%s] TELEGRAM TEST (%s)\n' "$hostname" "$stamp"
    printf '%s\n' "Homelab Telegram notifications are working."
    printf '%s\n' "Dashboard: http://10.201.0.2:3000"
  '';

  backupFailureNotify = pkgs.writeShellScript "homelab-backup-failure-notify" ''
    set -eu
    ${backupFailureMessage} | ${telegramSender}/bin/homelab-telegram-send
  '';

  telegramTestNotify = pkgs.writeShellScript "homelab-telegram-test-notify" ''
    set -eu
    ${testMessage} | ${telegramSender}/bin/homelab-telegram-send
  '';
in
{
  config = lib.mkMerge [
    {
      systemd.tmpfiles.settings."20-homelab-notify" = lib.mkIf telegramEnabled {
        ${notifyDirectory} = {
          d = {
            mode = "0700";
            user = "root";
            group = "root";
          };
        };
      };
    }
    (lib.mkIf telegramEnabled {
      sops.secrets = {
        homelab-telegram-bot-token = {
          sopsFile = telegramSecretsFile;
          key = "bot-token";
        };
        homelab-telegram-chat-id = {
          sopsFile = telegramSecretsFile;
          key = "chat-id";
        };
      };

      sops.templates."homelab-telegram.env" = {
        content = ''
          TELEGRAM_BOT_TOKEN=${config.sops.placeholder.homelab-telegram-bot-token}
          TELEGRAM_CHAT_ID=${config.sops.placeholder.homelab-telegram-chat-id}
        '';
        mode = "0400";
        restartUnits = [ "homelab-health.service" ];
      };

      systemd.services.homelab-telegram-test = {
        description = "Send a Telegram notification test message";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          EnvironmentFile = config.sops.templates."homelab-telegram.env".path;
          ExecStart = "${telegramTestNotify}";
          TimeoutStartSec = "30s";
          DynamicUser = true;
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
    })
    (lib.mkIf (telegramEnabled && backupEnabled) {
      systemd.services."restic-backups-homelab-state".onFailure = [
        "homelab-backup-failure-notify.service"
      ];

      systemd.services.homelab-backup-failure-notify = {
        description = "Send a Telegram alert when the Homelab Restic backup fails";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          EnvironmentFile = config.sops.templates."homelab-telegram.env".path;
          ExecStart = "${backupFailureNotify}";
          TimeoutStartSec = "30s";
          DynamicUser = true;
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
    })
  ];
}
