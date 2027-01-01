# Media verification runbook

Dated evidence and migration notes for the media stack. This is historical/operator evidence; the current reference configuration lives in [../media-stack.md](../media-stack.md).

## USB media migration (completed 2026-12-27)

- Disk: 2 TB Seagate ST2000DM001-1CH164 (Z1E66CLJ) in Intenso enclosure.
- Partition formatted as ext4 (`HOMELAB_MEDIA`, UUID `2d046c36-2fa3-4c82-b50e-f76deb1e5294`).
- Preflight: clean ext4, never mounted, 4 KiB blocks, journaling enabled, zero reserved blocks; USB link 5 Gbit/s.
- SMART: zero reallocated/pending/offline-uncorrectable sectors; extended test initially aborted by enclosure at 90% remaining until 60s SMART polling kept bridge active.
- Final checks passed: short offline SMART OK; full read-only `badblocks -b 4096 -sv` pass completed (0 bad blocks, 1.8 TiB read); extended SMART completed without error on 2026-12-27 04:26:55 CET (`PASSED`).

Migration execution (2026-12-27):
1. Stopped writers and mounted USB by UUID at staging path.
2. Copied SD media tree with `rsync -aHAX --numeric-ids` (trailing slashes), 12,377,340,195 bytes.
3. Verified with checksum dry-run (`--dry-run --checksum --itemize-changes`) with no differences.
4. Activated `homelab-pi-jellyfin-usb` (USB mount gated media writers/init).
5. Confirmed `/dev/sda1` mounted at `/srv/homelab-media` (`rw,noatime`), hardlinks preserved.

Rollback remains available by switching to `homelab-pi-media` and using the retained SD media copy.

## M5 end-to-end verification (2026-12-27)

Two Seerr requests validated both language profiles:

- **VOSTFR** — request 3, Brazil (1985), TMDB 68, default `VOSTFR 1080p` (ID 8). Imported to USB library; embedded French subtitles selected by Jellyfin Smart mode (`fra`). Chromecast playback over LAN confirmed correct French subtitles. Session used direct video/audio with container remux (MKV->MP4), not heavy transcode.
- **VF** — request 4, Daaaaaalí! (2024), TMDB 1045770, manual `VF 1080p` (ID 9). Imported VFF release (`VFF - French - Dolby Digital - 5.1`). Safari playback direct video/audio with container remux.

Result: per-request VF/VOSTFR selection, 1080p rules, subtitle handling, and representative playback verified.

## Abyss theme verification (2026-12-26)

- Activated as generation 13 (`/nix/store/5836asf4xmbzdkypxpcsracnb16if31p-nixos-system-homelab-pi-26.11.20261223.a70507a`), later rebooted onto it.
- Jellyfin used patched webdir `/nix/store/4cx7ybnm8qmsc5x6dya6nn3szdh2psfi-jellyfin-web-abyss/share/jellyfin-web`.
- `/web/abyss/abyss.css` and Spotlight assets returned HTTP 200 on loopback and over WARP.
- Branding API returned `@import url('/web/abyss/abyss.css');`.
- Admin display preferences reconciled (`dark` themes, home sections, backdrops on).
- Operator confirmed visual rendering after hard refresh.

## Private web route and local access verification (2026-12-27)

Generation 23 (`homelab-pi-jellyfin-usb`) verified:
- Jellyfin listened on `0.0.0.0:8096`; Seerr on `10.201.0.2:5055`; old `10.201.0.3` removed.
- LAN: `http://192.168.0.59:8096` returned 200; LAN `:5055` and `:22` timed out.
- WARP: `:8096` and `:5055` on `10.201.0.2` returned 200; `:22` on `10.201.0.2` timed out.
- After reboot, USB mount and services healthy; endpoints still returned 200.
- Operator removed obsolete Cloudflare `10.201.0.3/32` route.

## Public indexers verification (2026-12-26)

- Prowlarr `testall` passed for YTS, Torrent9, The Pirate Bay, LimeTorrents, EZTV (EZTV via FlareSolverr).
- Apps synced to Radarr/Sonarr as expected; retired M4 test indexer removed.
- FlareSolverr headless Chromium observed; stack memory roughly ~2.0 GiB used of 3.7 GiB during checks (no swap).

## Language profiles verification (2026-12-26)

- Recyclarr created/synced `VOSTFR 1080p` and `VF 1080p` in Radarr/Sonarr.
- Seerr defaults: VOSTFR profile; VF selectable manually.
- Previous built-in profiles remained but not default.

## Subtitles verification (2026-12-26)

- `bazarr-subtitles.service` and `jellyfin-subtitle-preferences.service` active.
- Single French profile `Français (VOSTFR/VF)` (default movies/series), French-only language enabled.
- Jellyfin admin user had `SubtitleLanguagePreference=fra`, `SubtitleMode=Smart`.

## Production stack verification snapshot (2026-12-26)

`homelab-pi-media` generation 12 active/booted before later USB cutover:
- All readiness targets active; no failed units.
- Service users/groups and shared media permissions matched design.
- Seerr request for Big Buck Bunny flowed Radarr -> qBittorrent -> import -> Jellyfin library refresh.
- Hardlink/import and checksum verified.
- Resource usage measured; no swap/tuning changes required at that point.

For current production status, use [../../ROADMAP.md](../../ROADMAP.md).
