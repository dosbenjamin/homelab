# Backup and restore drill runbook

## Scope

This runbook covers the Restic/Cloudflare R2 backup restore drill for `homelab-pi-jellyfin-usb` application state.

Backed up:
- `/var/lib/homelab-media`
- `/var/lib/recyclarr`

Not backed up:
- `/srv/homelab-media` (media library/downloads)
- caches/logs, Nix store, Pi age private key

## Preconditions

- WARP/Access SSH available.
- `secrets/backup.json` deployed and Restic repo initialized.
- Known-good snapshot exists.
- Operator has rollback path and time window.

## Restore drill procedure (safe pattern)

1. Record active/booted generations and current health.
2. Ensure a fresh backup/snapshot exists.
3. Stop media services that write state.
4. Restore snapshot to staging directory:

```sh
sudo -n install -d -o root -g root -m 0700 /var/backups/homelab-restore
sudo -n restic-homelab-state restore latest --target /var/backups/homelab-restore
```

5. Inspect restored tree and validate SQLite DBs (`PRAGMA quick_check`).
6. Move current state aside (rollback copy), restore staged state with ownership preserved:

```sh
sudo -n rsync -aHAX --numeric-ids /var/backups/homelab-restore/var/lib/homelab-media/ /var/lib/homelab-media/
sudo -n rsync -aHAX --numeric-ids /var/backups/homelab-restore/var/lib/recyclarr/ /var/lib/recyclarr/
```

7. Start services/readiness targets and verify:
   - no failed units
   - health status
   - Jellyfin libraries / Arr APIs / Prowlarr indexers / Seerr/qBittorrent/Bazarr responses
   - WARP endpoints (`3000/8096/5055`)
8. Reboot-check when appropriate (mounts/services/endpoints).
9. Clean staging/rollback copies after acceptance and record result in ROADMAP.

## Last verified drill (2026-12-27)

- Host/config: `homelab-pi-jellyfin-usb` generation 26 (booted after reboot).
- Backup: R2 Restic snapshots created (`123eb502`, later online snapshot `42a450c1`, 35.3 MiB, ~14s). Read-data check passed.
- Failure simulation: stopping `bazarr.service` increased health errors and `/health` returned 503; recovery restored baseline.
- Restore: snapshot `42a450c1` restored to staging (834 files/dirs, 35.3 MiB), all 9 SQLite DBs passed `quick_check`, live state replaced safely, services recovered.
- Verification: no failed units; Jellyfin libraries present; Radarr movies present; Prowlarr indexers present; Bazarr/Seerr/qBittorrent APIs responded; WARP endpoints returned 200.
- Reboot: `/srv/homelab-media` mounted from `/dev/sda1` (`ext4`, `rw,noatime`), services healthy.

## Known follow-up (not backup failure)

- Prowlarr EZTV definition/availability warnings observed; tracked in ROADMAP.
