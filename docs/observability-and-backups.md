# Observability and backups

This page describes the M6 monitoring dashboard, health checks and encrypted
off-site backups for the production `homelab-pi-jellyfin-usb` output. See
[ADR 0011](decisions/0011-observability-and-backups.md) for the decisions and
trade-offs.

## Homepage dashboard

Homepage is declared in `hosts/homelab-pi/monitoring.nix` and is available
only through WARP:

- `http://10.201.0.2:3000`

The firewall accepts Homepage loopback traffic on TCP 3000 for the private
`10.201.0.2` route; LAN access is not opened. No Cloudflare Access policy or
additional login is configured. The application API keys are rendered by
sops-nix into a root-only environment file; they are not stored as plaintext
in the Nix store.

The dashboard shows:

- Pi resource usage, temperature, CPU, memory, uptime, SD and USB disks;
- Jellyfin library and now-playing information;
- Seerr pending, processing and available requests;
- Radarr and Sonarr wanted/found items and detailed download queues;
- Prowlarr indexer activity;
- Bazarr missing movie and episode subtitles;
- qBittorrent leech/download/seed counts and leech progress;
- a **Santé du Pi** tile summarising the health checks below.

Jellyfin (`http://10.201.0.2:8096`) and Seerr (`http://10.201.0.2:5055`) remain
clickable. Radarr, Sonarr, Prowlarr, Bazarr and qBittorrent UIs are
intentionally not exposed; their status and queues appear through Homepage.

## Health checks

`homelab-health.timer` runs `homelab-health.service` every minute. The script
is repository-owned and uses only Python's standard library, `systemctl`,
`smartctl` and local HTTP probes. It writes
`/run/homelab-health/status.json`; `homelab-health-http.service` exposes it on
`127.0.0.1:8099` (`/status.json` and `/health`). `/health` returns HTTP 503
when the status is `error`, when the status file is older than five minutes,
or when the file is missing; a `warn` status still returns 200 and is shown in
the status label.

Checks and thresholds:

- SoC temperature: warning at 70 °C, error at 80 °C.
- SD root filesystem: warning at 80 % used, error at 90 %.
- USB media mount: error when `/srv/homelab-media` is not a mountpoint, shares
  the SD filesystem or is at least 90 % used (warning at 80 %).
- USB SMART health: `smartctl -H` against the recorded disk, cached for 6 hours
  on success and 10 minutes on failure to avoid waking the disk excessively.
- systemd: every failed unit and the key media/access units and readiness
  targets (`cloudflared-homelab-pi`, `sshd`, Jellyfin/Arr/qBittorrent/Seerr/
  Recyclarr readiness, Bazarr, FlareSolverr).
- HTTP/API: Jellyfin `/health`, Seerr `/api/v1/status`, qBittorrent root,
  Bazarr `/api/system/status`, and Radarr/Sonarr/Prowlarr health endpoints.
  Arr warnings and errors are copied into the status details.
- Backup freshness: when the R2 backup manifest exists, the last successful
  Restic run timestamp is read from `/var/lib/homelab-backup/last-success`.
  Warning after 26 hours, error after 48 hours. Without the manifest, a
  warning says the backup is not configured.

Inspect the current status over Access SSH:

```sh
ssh benjamin@10.201.0.1 'sudo -n cat /run/homelab-health/status.json'
ssh benjamin@10.201.0.1 'sudo -n journalctl -u homelab-health.service -n 20 --no-pager'
```

### Telegram error notifications

Telegram alerts are optional and use a dedicated encrypted manifest,
`secrets/telegram.json`, with two keys:

- `bot-token` — token from `@BotFather`
- `chat-id` — private chat ID between the operator and the bot

The feature is enabled when that manifest exists. The token and chat ID are
rendered into a root-only environment file; messages are sent with HTTPS to
`api.telegram.org` using plain text and no link previews.

Create the bot in Telegram, send it a message from the private chat, then
run from the Mac checkout:

```sh
nix shell --inputs-from . nixpkgs#sops -c \
  ./scripts/create-telegram-secrets.sh
git add secrets/telegram.json
```

The helper can query `getUpdates` to list candidate chat IDs if you do not
know it yet. Deploy afterwards, then send a test message:

```sh
ssh benjamin@10.201.0.1 'sudo -n systemctl start homelab-telegram-test.service'
```

Behaviour:

- Only **errors** trigger Telegram messages. Warning-only changes stay on
  Homepage and in `/run/homelab-health/status.json`.
- The last successfully notified error set is stored in
  `/var/lib/homelab-notify/state.json` (root-only).
- A message is sent when a new error appears, when the error set changes, or
  when all errors clear; identical errors do not repeat every minute.
- A failed send leaves the state unchanged so the next health cycle retries.
- Messages include `http://10.201.0.2:3000`; WARP is assumed active on the
  phone.
- If the Restic backup service fails, `homelab-backup-failure-notify.service`
  sends an immediate alert with instructions to inspect
  `sudo journalctl -u restic-backups-homelab-state.service` on the Pi.

Limits: if the Pi or its Internet connection is down, no Telegram alert can
be sent; warnings are not paged; and Telegram is an external third party, so
messages contain only technical diagnostics, never secrets or media titles.

Telegram notifications were activated on `homelab-pi-jellyfin-usb` generation
28 on 2026-12-27. `homelab-telegram-test.service` succeeded, and the health
state file recorded the initial Prowlarr error. A simulated `bazarr.service`
failure sent a new error alert and, after recovery, partial-resolution
messages for the stopped service and unreachable API; the state returned to
the Prowlarr-only error. `homelab-backup-failure-notify.service` was started
manually and succeeded, and `restic-backups-homelab-state.service` shows the
`OnFailure` hook; no token values appeared in unit journals.

The first reboot exposed boot-time alert noise: the health timer ran before
the media stack was ready and sent transient error updates. Generation 29
adds a seven-minute boot grace period (`NOTIFY_BOOT_GRACE_SECONDS = 420`) during
which notifications are suppressed while the dashboard status is still
updated and the previous notified state is preserved. The grace logic was
verified with a simulated uptime; the Pi currently runs generation 29 active
with generation 28 booted until the next reboot.

## Encrypted R2 backups

Backups use the native NixOS `services.restic.backups.homelab-state` module in
`hosts/homelab-pi/backup.nix`. They are enabled when
`secrets/backup.json` exists in the repository. The manifest is encrypted with
sops for the Pi age recipient and contains:

- `restic-password`
- `r2-account-id`
- `r2-bucket`
- `r2-access-key-id`
- `r2-secret-access-key`

The repository URL and R2 environment are rendered at runtime by sops-nix into
`/run/secrets/rendered/` with root-only permissions. Restic connects to the
private R2 bucket using the S3-compatible endpoint and encrypts data locally
before upload.

### Initial R2 setup

Create a private R2 bucket and an API token restricted to that bucket, then
run the helper from the enrolled Mac:

```sh
nix shell --inputs-from . nixpkgs#sops -c \
  ./scripts/create-backup-secrets.sh
```

The script prompts for the R2 account, bucket and token values, generates a
Restic repository password and writes `secrets/backup.json` encrypted to the
Pi age recipient. Save the printed Restic password in the password manager or
another location outside the Pi; without it the R2 snapshots cannot be
decrypted. Add the manifest to Git before deploying so the flake includes it:

```sh
git add secrets/backup.json
```

Cloudflare R2 bucket and token management remains external Cloudflare
control-plane state; record the bucket name and token scope in the deployment
notes without committing secret values.

### Schedule and scope

- Timer: daily at 04:00 with up to 15 minutes of random delay, persistent
  across missed runs.
- Scope: `/var/lib/homelab-media` and `/var/lib/recyclarr` only.
- Excluded by design: `/srv/homelab-media` (library, downloads, subtitles
  beside media), service logs, Recyclarr's downloadable `resources/` cache,
  Jellyfin caches/transcodes outside the state root, the Pi age private key
  and the Nix store.
- Before each run, `homelab-backup-snapshot` copies the state trees to
  `/var/backups/homelab-state` while the stack keeps running. Non-database
  files are copied with `rsync -aHAX` preserving ownership and permissions;
  SQLite databases (including WAL contents) are copied with SQLite's online
  backup API and validated with `PRAGMA quick_check`. Restic uploads the
  staged copy and the staging directory is removed afterwards.
- Retention after each backup: 7 daily, 4 weekly and 6 monthly snapshots, then
  Restic prune. A 10 % read-data check runs after the backup and prune.
- `/var/lib/homelab-backup/last-success` is written only after backup, prune
  and check all succeed. The health check uses this timestamp.

Manual verification and restore commands are available through the generated
root wrapper (run on the Pi as root through Access SSH):

```sh
sudo -n restic-homelab-state snapshots
sudo -n restic-homelab-state check
```

### Restore drill and restore steps

The R2 backup and restore drill must be executed and recorded before M6 is
marked done. The procedure below restores the state into a staging directory
first, so it can be inspected before replacing live state.

1. Confirm the active generation and take a manual backup of the current
   state as a rollback copy. Stop the media services.
2. Restore the latest snapshot to a staging path:

   ```sh
   sudo -n install -d -o root -g root -m 0700 /var/backups/homelab-restore
   sudo -n restic-homelab-state restore latest \
     --target /var/backups/homelab-restore
   find /var/backups/homelab-restore/var/backups/homelab-state/var/lib
   ```

3. Verify the expected `homelab-media` and `recyclarr` trees exist with
   ownership and permissions. Keep the current state moved aside, then copy
   the staged `var/lib/homelab-media` and `var/lib/recyclarr` trees to `/`
   with `rsync -aHAX --numeric-ids` to preserve ownership, permissions and
   hardlinks.
4. Start `bazarr.service` and the readiness targets (`jellyfin-ready`,
   `radarr-ready`, `sonarr-ready`, `prowlarr-ready`, `qbittorrent-ready`,
   `seerr-ready`, `recyclarr-ready`). Verify no failed units, Homepage health
   status `ok`, Jellyfin libraries, Arr connections and a new Seerr request or
   existing library playback.
5. Remove the staging directory after verification and record the result in
   the roadmap. If validation fails, stop services and restore the moved-aside
   state.

## Disaster recovery

The repository is in Git (private GitHub remote) and contains the declarative
configuration, documentation and encrypted sops manifests. The Pi age
identity is backed up separately with a passphrase; keep the passphrase and the
encrypted identity file outside the Pi. The Restic password must also exist
outside the Pi (password manager), not only inside sops on the Pi.

- **Corrupted or deleted application state, Pi still reachable:** use the
  Restic restore procedure above from the latest snapshot.
- **SD card lost or Pi cannot boot:** build a fresh image for `homelab-pi` with
  `scripts/build-install-image.sh`, restore the Pi age identity over LAN
  provisioning access as described in
  [installation and recovery](installation-and-recovery.md#age-identities-and-recovery),
  activate the production generation with the flake, then restore state from
  R2 using the procedure above. The USB media disk is independent and can be
  reconnected; if the media disk is also lost, re-acquire media from the
  authorized sources.
- **Pi lost or replaced:** provision a new Pi with the same flake and a new
  or restored age identity. Restore the Restic snapshot from R2 using the
  password and R2 token stored outside the Pi, or restore the encrypted age
  identity first and decrypt the R2 token from sops. Re-create the Cloudflare
  tunnel binding and routes from the documented control-plane state if the
  host identity changed.

Record every drill, including the commit and snapshot used, in the roadmap
and in this document.

## Verification results (2026-12-27)

- Homepage, the health timer and the Restic/R2 configuration are deployed on
  the Pi as `homelab-pi-jellyfin-usb` generation 26. The Pi was rebooted on
  2026-12-27 and booted generation 26 with `/srv/homelab-media` mounted from
  `/dev/sda1` (`ext4`, `rw,noatime`). All readiness targets and services were
  active with no failed units, and `http://10.201.0.2:3000`,
  `http://10.201.0.2:8096` and `http://10.201.0.2:5055` returned HTTP 200 over
  WARP; TCP 3000 remained closed on the LAN.
- `homepage-dashboard`, `homelab-health-http`, `homelab-health.timer` and
  `restic-backups-homelab-state.timer` are active. The health timer also ran
  after the reboot and preserved the backup marker in
  `/var/lib/homelab-backup/last-success`.
- The R2 Restic repository was initialized on 2026-12-27. The first snapshot
  (`123eb502`, 110.2 MiB) was followed by an online snapshot (`42a450c1`,
  35.3 MiB) taken in 14 seconds without restarting any media service; all
  service start timestamps were unchanged. The post-backup 10 % read-data
  check passed and the health tile reports a fresh backup.
- **Simulated failure detection:** stopping `bazarr.service` raised the health
  result from 1 error / 4 issues to 3 errors / 6 issues, adding
  `bazarr.service: inactive` and `bazarr API statut HTTP injoignable`.
  Restarting Bazarr brought the API back in 38 seconds and the health result
  returned to its baseline. The `/health` endpoint returned HTTP 503 while
  errors were present.
- **Restore drill:** the latest snapshot `42a450c1` was restored from R2 to a
  staging directory: 834 files/dirs (35.3 MiB) restored with service ownership
  preserved, and all 9 SQLite databases passed `PRAGMA quick_check`. The live
  restore then stopped the media services, moved the current state aside,
  copied the restored `homelab-media` and `recyclarr` trees into `/var/lib`
  with `rsync -aHAX --numeric-ids`, restarted Bazarr and all readiness targets,
  and verified no failed units. Jellyfin exposed libraries `Movies` and
  `Shows`, Radarr listed `Big Buck Bunny`, `Brazil` and `Daaaaaalí!`, Prowlarr
  listed its five configured indexers, and Bazarr, Seerr and qBittorrent APIs
  responded; Homepage, Jellyfin and Seerr returned HTTP 200 over WARP. The
  staging directory and pre-restore copy were removed after verification.
- **Known follow-up:** Prowlarr reports `IndexerNoDefinitionCheck` for its EZTV
  indexer (its schema/definition is not loaded), and several indexer
  availability warnings appeared during verification. This is a media-stack
  follow-up separate from the backup/restore path; update warnings from Radarr,
  Sonarr and Prowlarr are shown as warnings.
