# Media stack

Current reference for the Pi media stack. For dated validation/migration evidence, see [runbooks/media-verification.md](runbooks/media-verification.md).

## Scope and outputs

- **Production output:** `.#nixosConfigurations.homelab-pi-jellyfin-usb` (active).
- **Rollback outputs:** `.#nixosConfigurations.homelab-pi-media` (SD-only media layout), `.#nixosConfigurations.homelab-pi` (base/recovery).
- **Services:** Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, Recyclarr, qBittorrent, native Bazarr, FlareSolverr.
- **Access:** private by default (WARP). Jellyfin also exposed on LAN TCP 8096 for Chromecast/local playback.

Related decisions: [ADR 0002](decisions/0002-media-stack-orchestration.md), [0007](decisions/0007-jellyfin-abyss-theme.md), [0008](decisions/0008-language-profiles.md), [0009](decisions/0009-local-jellyfin-and-web-address.md), [0013](decisions/0013-relaxed-french-profiles-and-manual-4k.md), [0014](decisions/0014-deterministic-telegram-media-bot.md).

## Storage layout

```text
/srv/homelab-media/                  # USB media mount (production)
  library/movies/
  library/tv/
  downloads/torrent/{radarr,sonarr}/

/var/lib/homelab-media/              # app state (SD)
  jellyfin/ radarr/ sonarr/ prowlarr/ seerr/ qbittorrent/ bazarr/

/var/lib/recyclarr/                  # Recyclarr native state
```

- Downloads and libraries share one filesystem for hardlinks/atomic moves.
- `.ignore` placeholders keep Jellyfin library roots present.
- USB mount is gated; media writers/init wait for the mount on the USB output.

## Access and network

| Service/UI | Address | Exposure |
| --- | --- | --- |
| Jellyfin | `http://10.201.0.2:8096` | WARP private route |
| Jellyfin | `http://192.168.0.59:8096` | LAN `end0` TCP 8096 only (DHCP reservation recommended) |
| Seerr | `http://10.201.0.2:5055` | WARP private route only |
| Homepage | `http://10.201.0.2:3000` | WARP private route only |
| Arr/Bazarr/qBittorrent UIs | loopback only | not exposed directly; use Homepage/API/bot |

Notes:
- `10.201.0.3` legacy Seerr address removed.
- No UDP 7359 discovery / mDNS declared.
- qBittorrent is loopback-only; no public/UI exposure.

## Declarative wiring

- Nixflix manages Jellyfin libraries/users, Seerr<->Jellyfin/Arr connections, Prowlarr apps, Arr download clients, Recyclarr sync.
- Native Bazarr is connected to Radarr/Sonarr with same API-key model.
- Recyclarr syncs French TRaSH profiles:
  - `VOSTFR 1080p` (default in Seerr)
  - `VF 1080p` (manual selection; VFF/VF2 preferred, VFQ fallback)
  - `VOSTFR 4K` / `VF 4K` (manual only, 2160p-only quality groups)
- 1080p profiles allow 720p fallback with lower minimum sizes (see ADR 0013). No automatic 4K/2K profile selection.

## Indexers

Authorized/public indexers configured declaratively (Prowlarr -> synced to Arrs): `YTS`, `Torrent9`, `World-torrent` (explicitly authorized 2026-12-27), `The Pirate Bay`, `LimeTorrents`, `EZTV` (via FlareSolverr). No private/indexer credentials added without explicit approval.

Known issue: Prowlarr EZTV definition/availability warnings have been observed; track in [ROADMAP](../ROADMAP.md).

## Subtitles and language behavior

- Bazarr profile: `Français (VOSTFR/VF)` (default).
- French full subs when audio is not French; forced French when audio is French.
- Jellyfin admin subtitle prefs: `fra` + `Smart`.
- Providers are free/no-account set configured in Nix; add account-backed providers only with explicit decision/secrets handling.

## Telegram media bot

Deterministic bot (no AI/model), systemd service, DynamicUser, outbound Telegram polling only, allowlisted chat ID. Secrets: `secrets/media-bot.json`.

Commands (English): `/request`, `/status`, `/find`, `/cancel <title>`, `/diagnose`, `/confirm`, `/cancel`, `/help`.

Behavior highlights:
- Seerr is the source of truth for requests.
- `/request` defaults to VOSTFR 1080p unless original language is French (then VF 1080p), unless profile explicitly provided.
- `/find` is localized fallback search (requires existing Seerr request/season context); can propose bypass candidates but requires explicit confirmations.
- `/cancel <title>` cancels active request/cleanup incomplete torrents+queue+Arr records; refuses imported/available media.
- Manual diagnostic: `sudo -n homelab-media-bot --once "<command>"` (use `MEDIA_BOT_READ_ONLY=1` for safe checks).

## Credentials and secrets

- `secrets/media-stack.json` (Arr/Seerr/qBittorrent creds), `secrets/bazarr-api.json`, `secrets/jellyfin.json`, `secrets/media-bot.json`.
- Encrypted with sops/age for Pi recipient only; never commit plaintext.
- Runtime delivery via sops-nix rendered/env/credential paths.

## Backups and restore

- App state is backed up by Restic/R2 (see [observability-and-backups.md](observability-and-backups.md)).
- Media library/downloads are not backed up.
- Manual ad-hoc state backup: `scripts/backup-media-state.sh`.
- Restore procedure: [recovery.md](recovery.md) and [runbooks/backup-restore-drill.md](runbooks/backup-restore-drill.md).

## Verification

Last known good verification (see runbook for details): USB migration + M5 VOSTFR/VF end-to-end playback + WARP/LAN access checks + Abyss theme verification + indexer/profile wiring checks.

Operational follow-ups are tracked in [ROADMAP.md](../ROADMAP.md).
