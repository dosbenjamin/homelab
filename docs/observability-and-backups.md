# Observability and backups

Reference for monitoring, alerts, and encrypted backups on `homelab-pi-jellyfin-usb`.

Related: [ADR 0011](decisions/0011-observability-and-backups.md), [ADR 0012](decisions/0012-telegram-error-notifications.md), [Recovery](recovery.md), [Backup/restore drill runbook](runbooks/backup-restore-drill.md).

## Dashboard

Homepage is configured in `hosts/homelab-pi/monitoring.nix` and exposed only over WARP:

- `http://10.201.0.2:3000`

Security posture:
- no LAN exposure;
- no Cloudflare Access policy / no extra app login (WARP enrollment is the boundary);
- API keys rendered by sops-nix to root-only env files.

Dashboard content: Pi resources/temp/disks, Jellyfin/Seerr/Arr/Bazarr/qBittorrent status, and a health summary tile.

## Health checks

`homelab-health.timer` runs every minute and writes `/run/homelab-health/status.json`; a local endpoint serves status on loopback (`127.0.0.1:8099`).

Checks include:
- SoC temperature thresholds (warn/error)
- SD/USB disk usage and USB mount validity
- USB SMART health (cached)
- failed systemd units / key service readiness
- local HTTP/API probes (Jellyfin, Seerr, Arrs, Bazarr, qBittorrent)
- backup freshness when backup is configured

Inspect:

```sh
ssh benjamin@10.201.0.1 'sudo -n cat /run/homelab-health/status.json'
ssh benjamin@10.201.0.1 'sudo -n journalctl -u homelab-health.service -n 50 --no-pager'
```

## Telegram alerts

Optional, enabled by `secrets/telegram.json` (sops-encrypted): `bot-token`, `chat-id`.

Behavior:
- sends on **error** state changes (new/changed/cleared), not warning-only noise;
- includes dashboard URL; no secrets/media-sensitive payloads beyond technical diagnostics;
- backup service failure triggers immediate notification hook.

Manual test:

```sh
ssh benjamin@10.201.0.1 'sudo -n systemctl start homelab-telegram-test.service'
```

## Restic / Cloudflare R2 backups

Configured by native NixOS Restic module in `hosts/homelab-pi/backup.nix`, enabled when `secrets/backup.json` exists.

Backup scope:
- includes: `/var/lib/homelab-media`, `/var/lib/recyclarr`
- excludes: `/srv/homelab-media` media/downloads, caches/logs, Nix store, age private key

Operational model:
- daily timer (persistent) with randomized delay
- pre-backup local staging snapshot (rsync + SQLite online backup/check)
- Restic backup to private R2 bucket (client-side encryption)
- retention/prune + read-data check
- success marker used by health freshness check

Useful commands:

```sh
ssh benjamin@10.201.0.1 'sudo -n restic-homelab-state snapshots | tail -n 20'
ssh benjamin@10.201.0.1 'sudo -n restic-homelab-state check'
```

## Restore and disaster recovery

- Restore drill procedure and latest recorded result: [runbooks/backup-restore-drill.md](runbooks/backup-restore-drill.md).
- Full recovery flows (SD loss, Pi replacement, key restore): [recovery.md](recovery.md).

Last drill status (2026-12-27): passed (R2 restore, SQLite checks, service/API verification, reboot verification).
