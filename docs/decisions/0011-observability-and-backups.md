# 0011: Lightweight observability and encrypted R2 backups

- Status: Accepted
- Date: 2026-12-27

## Context

The media stack runs on a 4 GiB Raspberry Pi with no swap. Operators need a
simple way to see service status, download progress, queue health, Pi
temperature and disk capacity, plus media-stack errors, without deploying a
heavy monitoring stack or exposing the backend application UIs.

M6 also requires encrypted off-site backups of application state and host
facts, a restore drill and disaster-recovery procedures. The existing manual
backup script creates a local age-encrypted archive but does not provide
scheduled off-site retention.

Homepage was selected as the single user-facing dashboard. The operator
confirmed that it will be reachable only through WARP, without Cloudflare
Access or an additional login layer, and that detailed Arr/Bazarr/qBittorrent
UIs do not need to be exposed. Cloudflare R2 was chosen as the backup target.

## Decision

- Run Homepage from the native NixOS `services.homepage-dashboard` module on
  the Pi. Configure it declaratively in Git with widgets for Jellyfin, Seerr,
  Radarr, Sonarr, Prowlarr, Bazarr, qBittorrent, Pi resources and a health
  summary. Keep its API keys in a sops-rendered environment file, never in
  the Nix store.
- Expose Homepage only on the existing WARP web address `10.201.0.2:3000`
  through loopback-only firewall rules. Do not add a Cloudflare Access policy,
  basic authentication or LAN access. Jellyfin and Seerr links keep using
  their existing addresses.
- Add a lightweight systemd timer that checks Pi temperature, SD and USB
  capacity, USB mount presence, SMART health, systemd units, service HTTP/API
  health, Arr health warnings and backup freshness. It writes a status file
  served on `127.0.0.1:8099`; Homepage displays the summary and marks the
  health tile unhealthy when a check fails. Telegram error notifications and
  immediate backup-failure alerts are defined in [ADR 0012](0012-telegram-error-notifications.md).
- Use native NixOS Restic backups to Cloudflare R2 with client-side
  encryption. Back up `/var/lib/homelab-media` and `/var/lib/recyclarr`,
  taking a local online snapshot (SQLite online backup for databases and
  `rsync` for other files) without stopping the media stack. Do not back up
  the media library, downloads, caches or logs.
- Keep Restic credentials and R2 tokens in a separate sops manifest encrypted
  for the Pi age recipient. Keep the Restic repository password backed up in
  the operator's password manager outside the Pi. Keep the Pi age identity
  backup independent of the R2 backup.

## Consequences

- Any WARP-enrolled device can read the dashboard and its media metadata
  without a second authentication step. This is accepted by the operator and
  is bounded by WARP enrollment; no detailed backend UIs are exposed.
- The health timer is intentionally small and repository-owned. It does not
  provide long-term metrics, graphs or paged alerts; those can be added later
  if a real need appears.
- A complete outage of the Pi cannot produce a local health alert or a fresh
  backup. A backup failure is visible after recovery through the freshness
  check.
- Backups cover application state, not the 1.8 TiB media library or subtitle
  files beside media. Those remain re-obtainable from authorized sources.
- The restore drill, simulated-failure check and boot verification succeeded
  on 2026-12-27; results are recorded in
  [backup/restore drill runbook](../runbooks/backup-restore-drill.md#last-verified-drill-2026-12-27).
