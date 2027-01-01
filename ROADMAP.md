# Roadmap

Updated: 2026-12-28

This file is the resumable source of truth for delivery status. Keep it short and actionable; put rationale in ADRs and detailed evidence in runbooks.

## Resume here

- **Status:** M6 complete. M3 remains open only for the physical recovery drill. M5 complete.
- **Now:** Deterministic Telegram media bot is deployed on `homelab-pi-jellyfin-usb` (generation 50 active, booted 48 until next reboot). `/cancel <title>` is implemented/deployed; live Telegram mutation tests are still pending.
- **Blocked:** Physical recovery drill not executed. Prowlarr EZTV definition/availability warnings need investigation. DHCP reservation for `192.168.0.59` recommended.
- **Next:** Test live Telegram commands on generation 50 (`/status`, `/find`, `/request`, `/cancel <title>` movie+series flows); optionally run real `/cancel Le Daim`; decide on private French indexers; reboot when convenient; run/record physical recovery drill to close M3; investigate Prowlarr EZTV.
- **Last validation:** `./scripts/validate.sh` passed (macOS, 2026-12-28) including flake checks, Python compile/tests, formatting/treefmt checks as wired by script.
- **Key refs:** [README](README.md), [docs index](docs/index.md), [media stack](docs/media-stack.md), [observability/backups](docs/observability-and-backups.md), [media runbook](docs/runbooks/media-verification.md), [backup drill runbook](docs/runbooks/backup-restore-drill.md), [ADR 0013](docs/decisions/0013-relaxed-french-profiles-and-manual-4k.md), [ADR 0014](docs/decisions/0014-deterministic-telegram-media-bot.md).

## Current production snapshot

- Production output: `homelab-pi-jellyfin-usb` (SD-only `homelab-pi-media` rollback retained).
- Access: WARP-only web (`10.201.0.2:3000/8096/5055`), LAN Jellyfin only (`192.168.0.59:8096`), SSH via Access (`10.201.0.1`).
- Media: Jellyfin/Arr/Seerr/Recyclarr/qBittorrent/native Bazarr active; VOSTFR default, VF/4K manual profiles; World-torrent authorized and configured.
- Ops: Homepage health checks + Telegram error/backup-failure alerts active; Restic/R2 backups and restore drill verified (2026-12-27).

## Milestones

### M0 — Repository bootstrap and architecture

Status: Done (2026-12-25)

- [x] Pin nixpkgs/tooling and commit lock
- [x] Base module + evaluation checks
- [x] Initial docs/ADRs/validation tooling

Done when: `./scripts/validate.sh` passes and repo is evaluable.

### M1 — Hardware inventory and NixOS installation

Status: Done (2026-12-25)

- [x] Inventory Pi hardware/storage/network
- [x] Add `hosts/homelab-pi` and install image workflow
- [x] Boot/install NixOS, verify rebuild + rollback + provisioning SSH
- [x] Record installation facts

### M2 — Host foundation

Status: Done (2026-12-25)

- [x] Firewall defaults, SSH hardening, admin user
- [x] Minimal services only
- [x] Remote deploy and rollback verified

### M3 — Secrets and private remote access

Status: In progress

- [x] sops-nix/age identity provisioned and backup procedure documented
- [x] Cloudflare tunnel + Access SSH working; temporary LAN provisioning retained for recovery
- [x] Private web routes/Jellyfin remote access verified
- [ ] Physical recovery drill (separate SD/provisioning image path) executed and recorded

Done when: secrets decrypt on host, private access works without public exposure, and recovery drill is tested.

### M4 — Declarative media stack

Status: Done (2026-12-26)

- [x] Nixflix/native Bazarr stack validated on Pi
- [x] Persistent state layout, permissions, wiring, Recyclarr
- [x] USB media migration completed and verified
- [x] Backup/restore procedure documented (automated in M6)

### M5 — Languages, quality profiles and subtitles

Status: Done (2026-12-27)

- [x] VOSTFR/VF profile model and Seerr workflow
- [x] Bazarr/Jellyfin subtitle preferences
- [x] End-to-end VOSTFR + VF playback verification

### M6 — Observability, backups and recovery

Status: Done (2026-12-27)

- [x] Homepage + health checks + Telegram error alerts
- [x] Encrypted Restic backups to Cloudflare R2
- [x] Restore drill + simulated failure detection + reboot verification

Evidence: [backup-restore-drill.md](docs/runbooks/backup-restore-drill.md), [observability-and-backups.md](docs/observability-and-backups.md).

### M7 — Future extensions

Status: Not started

- [ ] Add new hosts/services only for real needs
- [ ] Reassess architecture, security, backup, and resource impact before adding complexity

## Notes for future updates

- Update milestone checkboxes and this "Resume here" section after every task.
- Record blockers/next action concretely.
- Link to ADRs/runbooks instead of pasting long logs.
- Do not mark milestones done without evidence/validation.
