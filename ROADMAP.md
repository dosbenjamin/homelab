# Roadmap

Updated: 2026-12-28

This file is the resumable source of truth for delivery status. Architecture and rationale live in `docs/` and the ADRs; do not duplicate them here.

## Resume here

- Current milestones: M6 — Observability, backups and recovery is complete (2026-12-27), with Telegram error notifications added as an extension; M3 remains open only for the physical recovery check; M5 is complete.
- Current task: deterministic Telegram media bot implementation is in the repository (`hosts/homelab-pi/media-bot.nix`, `media-bot.py`, `scripts/create-media-bot-secrets.sh`) and its command package is deployed on the Pi. Its dedicated bot token and chat ID are stored encrypted in `secrets/media-bot.json`; `homelab-media-bot.service` is enabled and active on the Pi (generation 50 active, booted 48 until the next reboot), and a Telegram startup message was delivered successfully. The bot now defaults French-original titles to `VF 1080p` (no explicit `vf` needed) and is deployed in generation 49; generation 50 added `/cancel <title>` for active movie and series Seerr requests (explicit inline confirmation, incomplete qBittorrent torrent + Radarr/Sonarr + Seerr request/media cleanup, series season unmonitor/delete rules, refusal when media is already imported/available, and pending-grab pruning). A live read-only dry run on the Pi (`homelab-media-bot --once "/cancel Le Daim"`) matched Seerr request #12, both stuck *Le Daim* torrents, the Radarr queue/movie cleanup and the Seerr media record cleanup without mutating anything. Dry-run tests with live APIs passed for `/status Frozen 2` (request #7 completed/available, Radarr has file, qBittorrent state) and `/find Frozen 2 vf` (World-torrent `FRENCH.720p...-EXTREME` shown as `BYPASS REQUIRED` with `FR LQ` and `720p fallback`, plus `MULTi.1080p...-EXTREME` as `BYPASS REQUIRED` ambiguous MULTI). `/request` and series season parsing were verified from live Seerr search without submitting a mutation. French media discovery improvements and the media bot are deployed on active generation 48 (booted generation 47 after the 2026-12-27 reboot): `VOSTFR 1080p` stays the Seerr default, both 1080p profiles allow 720p and lower size thresholds, and manual `VOSTFR 4K`/`VF 4K` profiles (Radarr/Sonarr IDs 10/11) are synced from official French TRaSH UHD templates (2160p only). Recyclarr synced 26 new Radarr custom formats and 4 Sonarr custom formats; Seerr exposes all four profiles; `homelab-media-diagnose` is installed; `./scripts/validate.sh` passes. Telegram notifications remain active and verified (generation 28 + boot grace in generation 29). French indexer inventory found `World-torrent` (public, fr-FR) and private FR candidates; the operator approved the public indexer `World-torrent`, which is now configured in Prowlarr and synced to Radarr and Sonarr. Prowlarr EZTV definition error remains unresolved. See [ADR 0013](docs/decisions/0013-relaxed-french-profiles-and-manual-4k.md) and [media stack](docs/media-stack.md#flexible-profiles-and-manual-4k-fallback-2026-12-27). M6 completed on `homelab-pi-jellyfin-usb` generation 26 (booted and restore-verified on 2026-12-27). WARP-only Homepage is at `http://10.201.0.2:3000` with sops-rendered keys; `homelab-health.timer` checks Pi/media health every minute; Restic/R2 backups succeeded (snapshots `123eb502` and `42a450c1`; the 35.3 MiB online snapshot took 14 seconds without restarting services and passed the 10 % read-data check). The simulated failure stopping `bazarr.service` raised errors from 1 to 3 (inactive unit and unreachable Bazarr API) and recovered in 38 seconds. The restore drill restored snapshot `42a450c1` from R2 with ownership preserved, all 9 SQLite `quick_check` passes, live state swap, all readiness targets active, Jellyfin libraries, Radarr movies, Prowlarr indexers and service APIs verified, then reboot verified `/srv/homelab-media` mounted from `/dev/sda1` and WARP endpoints returning HTTP 200. See [observability and backups](docs/observability-and-backups.md#verification-results-2026-12-27) and [ADR 0011](docs/decisions/0011-observability-and-backups.md). The production stack remains on the verified USB/media layout: `http://10.201.0.2:8096` (Jellyfin WARP), `http://192.168.0.59:8096` (Jellyfin LAN), `http://10.201.0.2:5055` (Seerr WARP). See the [media stack configuration](docs/media-stack.md), [ADR 0008](docs/decisions/0008-language-profiles.md) and [ADR 0009](docs/decisions/0009-local-jellyfin-and-web-address.md). M5 end-to-end verification is recorded in [media stack](docs/media-stack.md#m5-end-to-end-verification-2026-12-27).
- Blockers: physical recovery still needs a live check. Health reports a Prowlarr `IndexerNoDefinitionCheck` error for its EZTV indexer (schema/definition not loaded) plus indexer-availability and application update warnings; the EZTV issue needs separate investigation. The operator removed the obsolete Cloudflare `10.201.0.3/32` route; a DHCP reservation for `192.168.0.59` remains recommended for stable Chromecast URLs.
- Next action: test the live Telegram commands on generation 50 (allowlist, `/status`, `/find`, confirmation, double-confirm bypass, `/request` film and series seasons, `/cancel <title>` for movie and series without imported files), and use `/cancel Le Daim` to clear the stuck request if desired. Then test a new VF request, decide on private French indexers, reboot at a convenient time to boot the latest generation, arrange/record the physical recovery test to close M3, investigate the Prowlarr EZTV definition and indexer warnings, and optionally reserve `192.168.0.59` in the router DHCP.
- Last validation: `./scripts/validate.sh` passed on macOS (flake checks for `homelab-pi`, `homelab-pi-media` and `homelab-pi-jellyfin-usb`; Python `py_compile` + 25 unit tests; whitespace check). On 2026-12-28 security/QA hardening was added in the repo (not deployed): Telegram notification services run as sandboxed `DynamicUser`; `homelab-health` extracted to `hosts/homelab-pi/health-check.py` with tests and notification text switched to English; media bot gained `MEDIA_BOT_READ_ONLY=1` guard for mutating actions plus audit logs; notification sender extracted to `hosts/homelab-pi/telegram-send.py` with tests; `tests/` and `.github/workflows/validate.yml` added; `scripts/validate.sh` now runs Python checks. On 2026-12-28 generation 50 was built with the Linux builder, copied over Access SSH and activated as generation 50 with `nixos-rebuild switch`; the active system is `/nix/store/zzrxddpy417n18i27pm07hbj165854vl-nixos-system-homelab-pi-26.11.20261223.a70507a`, `homelab-media-bot.service` is active, no units failed, `/help` lists `/cancel <title>`, and a live read-only `--once "/cancel Le Daim"` dry run showed both stuck torrents, the Radarr queue/movie cleanup and Seerr request/media deletion. The new bot is not yet exercised with a live Telegram cancellation mutation. `./scripts/validate.sh` passed. On 2026-12-28 `python3 -m py_compile hosts/homelab-pi/media-bot.py`, mocked local checks for `/cancel <title>` (movie cleanup of both stuck *Le Daim* torrents, imported-movie refusal, qBittorrent failure abort, `/cancel` no-arg pending cleanup, series delete, imported-season refusal, multi-request selection, partial season unmonitor with other request/media kept, files outside cancelled season preserved, already-gone request no-op) and the earlier mocked checks passed for normalized release/qBittorrent title matching, torrent infohash parsing, HTTP 409 tracking, already-imported movie reporting, `/status` availability and complete-seeding output, and `/find` defaulting to the Arr VF profile; `/request` and `/find` now default French-original titles (TMDB `originalLanguage=fr`) to `VF 1080p` unless a profile is given, with mocked checks passing; generation 49 is active on the Pi (`homelab-media-bot.service` active, no failed units, WARP endpoints `:3000`/`:8096`/`:5055` returning 200/302/307, `--help` shows the new default), activation done with `nixos-rebuild switch` over Access SSH. On 2026-12-27 generation 26 was activated, rebooted and verified: `/srv/homelab-media` mounted from `/dev/sda1` (`ext4`, `rw,noatime`), all readiness targets and services active with no failed units, `http://10.201.0.2:3000`/`:8096`/`:5055` returned HTTP 200 over WARP, LAN port 3000 closed, health timer active, Restic R2 online snapshot and read-data check passed, simulated Bazarr failure detected and recovered, and the R2 restore drill completed with all data and service checks passing. Generation 28 then activated Telegram notifications; `homelab-telegram-test.service` and `homelab-backup-failure-notify.service` succeeded, a simulated `bazarr.service` failure and recovery updated `/var/lib/homelab-notify/state.json` and sent notifications, and no token values appeared in journals. Generation 29 added the boot-time grace period and was verified with a simulated uptime check. Generations 30–33 relaxed the French 1080p profiles, added manual `VOSTFR 4K`/`VF 4K` profiles (2160p only), installed `homelab-media-diagnose`, and were verified through Recyclarr sync, Radarr/Sonarr quality profile API checks, Seerr profile discovery and `./scripts/validate.sh`. The approved public French indexer `World-torrent` was added to Prowlarr (authorized 2026-12-27), passed `testall`, returned French/multi search results, and was synced to Radarr and Sonarr. The deterministic Telegram bot package was added and deployed with dry-run verification of `/status` and `/find` (including FR LQ / 720p verdicts); after `secrets/media-bot.json` was created it was deployed again and `homelab-media-bot.service` is active and sent its startup message. Generation 42 fixed the inline-keyboard send path; mocked live-API checks passed for movie `/request` up to confirmation, series `/request` through the season selector, and `/find` through the grab confirmation without mutating Seerr or qBittorrent. Generation 43 fixed `/status` qBittorrent matching to require the movie year (so Frozen 2013 no longer lists the Frozen II torrent, while Frozen II still does), and generation 44 skipped the redundant profile prompt when the profile was already supplied. Generation 45 added a `/status` hint pointing to `/find <title> <profile>` when media is missing without an Arr queue entry or matching torrent; verified on Frozen (2013) where Torrent9 returns 0 for `Frozen 2013` but `/find frozen vf` finds the 1080p FRENCH BluRay release `MATCHES PROFILE`. Generation 46 also adds the hint to `/request` success and duplicate-request messages (with `<season>` for series). A mocked verification briefly created Seerr request #9 / Radarr movie 9 because request #8 had been deleted in the meantime; both test-created entries were removed. Generation 47 enforces `/request` first: `/find` now refuses titles without an existing Seerr request (and series season not in the request), and manual grabs abort if the Seerr request disappeared; verified with Frozen (2013) refused without a request while Frozen II (#7) still returns localized candidates. Generation 48 added exponential backoff (1s doubling to 60s, reset after success) for Telegram `getUpdates` failures so boot-time network unavailability no longer busy-loops the bot; locally verified for consecutive failures and reset on success. On 2026-12-28 the repository media bot was extended with `/cancel <title>` for active movie and series Seerr requests (explicit inline confirmation, incomplete qBittorrent torrent + Radarr/Sonarr + Seerr request cleanup, series season unmonitor/delete rules, refusal when media is already imported/available, and pending-grab pruning) and deployed in generation 50. Before that, the media bot was fixed in the repository (not yet deployed) after a `/request`/`/find` incident where Radarr had already auto-grabbed the release: qBittorrent HTTP 409 and existing torrents (normalized title or infohash) are now treated as already present and tracked instead of failing, `/find` skips movies already imported or queued in Radarr and defaults to the Arr quality profile, and `/status` reports `Availability: available in Seerr/Jellyfin` plus `100.0% complete (seeding, no peers)` instead of `stalledUP` with the `8640000` ETA; mocked local checks and `py_compile` passed. On 2026-12-27 the Pi was rebooted onto generation 47: booted system matched generation 47, `/srv/homelab-media` is mounted from `/dev/sda1` (`ext4`, `rw,noatime`), all media services and the media bot are active with no failed units, `homelab-health.service` exited 0, and the WARP endpoints `:3000`/`:8096`/`:5055` returned HTTP 200/302/307. Main was pushed to origin through `82f4c15`. The earlier manual Frozen II grab completed, Radarr imported it and Seerr request #7 became available, confirming the manual path end to end. `./scripts/validate.sh` passed after the bot implementation. The `homelab-pi-jellyfin-usb` closure `/nix/store/k462lvzsv77w9k4jb3ryb0ck69119904-nixos-system-homelab-pi-26.11.20261223.a70507a` built on the Linux builder and was activated as generation 23: `/srv/homelab-media` is mounted from `/dev/sda1` (`rw,noatime`), the `rsync -aHAX --numeric-ids` copy and checksum dry-run were clean with hardlinks preserved, Brazil imported into the USB library and Jellyfin refreshed it with its embedded French subtitle, Jellyfin listens on `0.0.0.0:8096` and Seerr on `10.201.0.2:5055` with `.3` gone, and all readiness targets and services are active with no failed units. The Pi was rebooted on 2026-12-27 and booted generation 23 with the USB mount active at `/srv/homelab-media` and the same services healthy. Local `192.168.0.59:8096` and WARP `10.201.0.2:8096`/`:5055` returned HTTP 200; LAN ports 5055/22 and WARP port 22 timed out; `.3` no longer answers. The operator confirmed the three URLs and Access SSH over WARP, LAN port 22 blocked, and removed the Cloudflare `.3` route. M5 end-to-end verification passed: Brazil/VOSTFR played on Chromecast with the correct French embedded subtitles and Daaaaaalí!/VF played in Safari; see the [M5 end-to-end verification](docs/media-stack.md#m5-end-to-end-verification-2026-12-27). Generation 22 `/nix/store/awwfma6s4f0ph9z8dxvjwvbbbj031y9j-nixos-system-homelab-pi-26.11.20261223.a70507a` is the previous rollback and generation 21 `/nix/store/czglif0n2g6j3b4qh3xlj2jslq84q92y-nixos-system-homelab-pi-26.11.20261223.a70507a` is the SD-only rollback; generation 13 `/nix/store/5836asf4xmbzdkypxpcsracnb16if31p-nixos-system-homelab-pi-26.11.20261223.a70507a` is the earlier rollback generation.
- Storage preflight: ext4 reports clean and never mounted, the USB link negotiated 5 Gbit/s, and SMART shows no reallocated, pending or uncorrectable sectors (`PASSED`; 56,635 power-on hours at the completed extended test). The short offline test, a full read-only `badblocks` pass (0 bad blocks, 1.8 TiB read) and the extended offline SMART test all completed without error on 2026-12-27. See the [migration procedure](docs/media-stack.md#usb-media-migration) for the test details and mount settings.
- USB candidate validation: `homelab-pi-jellyfin-usb` is the active production output (generation 23); it gates Jellyfin, Radarr, Sonarr, qBittorrent, Bazarr and the media-directory initializer on the USB mount.
- Playback validation: the operator reported smooth playback of Big Buck Bunny from the enrolled client, and Jellyfin reported `DirectPlay` for the live session.
- Tunnel naming: the deployed production generation uses `cloudflared-homelab-pi` for the shared connector and its encrypted token; legacy `cloudflared-ssh` is stopped and inactive and no unused local connector remains.
- USB cutover completed: the disk passed short SMART, read-only `badblocks` (0 bad blocks, 1.8 TiB read) and extended SMART (`Completed without error` at 2026-12-27 04:26:55 CET using 60-second keepalive polling; `PASSED`, zero reallocated/pending/uncorrectable sectors). Media was copied, checksum-verified and switched to the USB mount on 2026-12-27; the SD media copy is retained as rollback. Brazil finished downloading and imported after the switch; Daaaaaalí! and Brazil are both present in the USB library.
- Theme output: the Jellyfin web client uses the pinned Abyss theme and Spotlight from `hosts/homelab-pi/jellyfin-abyss.nix` plus an idempotent admin display-preferences service; see [ADR 0007](docs/decisions/0007-jellyfin-abyss-theme.md), the [media stack configuration](docs/media-stack.md#jellyfin-theme-abyss) and the [theme verification](docs/media-stack.md#abyss-theme-verification-2026-12-26). It is active and booted on the Pi in generation 23 and was visually verified after a hard refresh.
- Permanent media output: `homelab-pi-jellyfin-usb` (generation 26, active and booted after the 2026-12-27 M6 verification reboot) is active on the Pi with the full Nixflix stack, native Bazarr, encrypted service credentials, media on the USB ext4 mount, network consolidation on `10.201.0.2`, Recyclarr's French `VOSTFR 1080p`/`VF 1080p` profiles, the authorized public/free indexers (`YTS`, `Torrent9`, `The Pirate Bay`, `LimeTorrents`, `EZTV` via FlareSolverr), the single `Français (VOSTFR/VF)` Bazarr profile and Jellyfin `fra`/`Smart` preferences. The SD-only `homelab-pi-media` generation 21 remains the rollback configuration; the encrypted state backup and workload measurement remain in the [media stack configuration](docs/media-stack.md).

## Milestones

### M0 — Repository bootstrap and architecture

Status: Done (2026-12-25)

Outcome: a pinned flake, safe base module, validation tooling and up-to-date architecture documentation, with no deployable host yet.

- [x] Pin nixpkgs to nixos-26.11 and tooling inputs in `flake.lock`
- [x] Add the hardware-independent base module and evaluation-only fixture
- [x] Add README, AGENTS, architecture and ADRs 0001–0006
- [x] Add `.gitignore`, formatter, checks and `scripts/validate.sh`
- [x] Run validation and record the result

Done when: `./scripts/validate.sh` passes and the roadmap records the result and next action.

### M1 — Hardware inventory and NixOS installation

Status: Done (2026-12-25)

Outcome: the Raspberry Pi runs NixOS with a reproducible, verified installation
path, routine remote rebuild/rollback and temporary key-based provisioning
access at its LAN DHCP address. Procedures are in
[docs/installation-and-recovery.md](docs/installation-and-recovery.md).

- [x] Complete host inventory — Raspberry Pi 4 Model B Rev 1.1, 4 GiB RAM (3.7 GiB visible, no swap), 29.7 GiB SD card (`mmcblk0p1` 30 MiB vfat firmware, `mmcblk0p2` 29.7 GiB ext4 root), `end0` Ethernet DHCP, NixOS 26.11/Linux 6.18.70
- [x] Record admin user, temporary provisioning SSH public key, timezone and locale
- [x] Add `hosts/homelab-pi` using the base module, SD-card boot, Ethernet DHCP, SSH hardening and temporary provisioning access
- [x] Choose host-specific images built from the flake for fresh installs (ADR 0006)
- [x] Add `scripts/build-install-image.sh` to fetch pinned NixOS inputs as needed and build the configured host image without embedding secrets
- [x] Verify the pinned NixOS 26.11 `sd-card` image includes Raspberry Pi 4 support (U-Boot, Pi 4 DTBs, generic kernel and extlinux); boot test still required
- [x] Configure a Linux builder for building the `aarch64-linux` image from macOS
- [x] Build the configured `homelab-pi` SD-card image on macOS through the Linux builder
- [x] Flash and boot-test the configured image on the Raspberry Pi 4 and SD card, including headless first-boot LAN provisioning
- [x] Install NixOS from the configured image
- [x] Verify NixOS rebuild and generation rollback
- [x] Verify temporary key-based SSH provisioning access on the LAN/private path
- [x] Record installation and recovery notes

Done when: the host boots the declared system, rollback has been tested, and installation facts are captured in `hosts/` and docs. No image is generated with assumed hardware facts.

### M2 — Host foundation

Status: Done (2026-12-25)

Depends on: M1

Outcome: host-specific composition with reliable storage, private networking and a minimal security baseline.

- [x] Compose the host configuration using the base module, setting `networking.hostName` from the recorded inventory
- [x] Configure firewall defaults, SSH hardening and admin users
- [x] Enable only services with an immediate purpose (OpenSSH for temporary provisioning, plus base Nix garbage collection)
- [x] Test build/deploy path and rollback on the real host after the M2 changes
- [x] Leave M2 active and verify fresh SSH over `end0`, sudo and the active firewall rules

Done when: the host configuration evaluates, the Mac deploys it to the Pi, a fresh SSH session over `end0` has working sudo, and generation rollback is verified.

### M3 — Secrets and private remote access

Status: In progress

Depends on: M2

Outcome: sops-nix/age is operational and the homelab is reachable privately through the existing Cloudflare Zero Trust organisation.

- [x] Provision the Pi age recipient and verify its encrypted backup
- [x] Provision the Pi age key outside Git and install images
- [x] Encrypt the shared tunnel token and configure runtime delivery through sops-nix
- [x] Pin sops-nix and configure the Pi to use its dedicated age identity
- [x] Verify first secret decryption and local connector activation on the Pi
- [x] Verify connector connectivity in Cloudflare during temporary activation
- [x] Activate the tested generation persistently
- [x] Inventory existing tunnels, routes and the WARP profile and check for overlap with the homelab routes.
- [x] Verify routing and CIDR overlap for the temporary web destination from the enrolled Mac
- [x] Retrieve a private HTTP page over WARP, verify SSH is unreachable on that route, and remove the temporary route
- [x] Confirm both scoped routes use the single `Homelab Pi` tunnel and record the design
- [x] Configure `cloudflared` and narrowly scoped private route(s) for web panels and pages only, with encrypted credentials
- [x] Activate Access-only SSH with a separate infrastructure target and remove the temporary key from the normal generation
- [x] Verify Access audit logging for a successful SSH session
- [x] Validate access from one enrolled device without opening public ports
- [x] Allow remote Direct Play through the private route for the tested profile, with LAN playback preferred ([ADR 0004](docs/decisions/0004-private-remote-access.md#jellyfin-web-pilot))
- [ ] Verify the physical SSH recovery procedure

Done when: secrets decrypt only on the host, a test device reaches the web panels and pages over WARP without broad LAN exposure, public hostnames or inbound ports, and SSH administration has been tested. The recovery procedure is documented in [installation and recovery](docs/installation-and-recovery.md).

### M4 — Declarative media stack

Status: Done (2026-12-26)

Depends on: M2, M3

Outcome: Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, Bazarr, Recyclarr and an authorized download client are installed and interconnected from Git.

- [x] Evaluate and build the Nixflix stack with native Bazarr on aarch64/NixOS 26.11 ([ADR 0002](docs/decisions/0002-media-stack-orchestration.md#compatibility-spike-2026-12-26))
- [x] Run the temporary Pi trial and verify initial API wiring, service readiness and rollback ([results](docs/media-stack.md#verified-on-pi-2026-12-26))
- [x] Create an encrypted backup of the stopped Pi test stack and Recyclarr state
- [x] Start the stack on an isolated restored copy and verify API wiring and rollback
- [x] Verify an authorized download, Seerr-to-Radarr request, manual Radarr import and Jellyfin original-stream delivery
- [x] Verify API wiring immediately after an in-place restart
- [x] Verify automated authorized acquisition and Radarr import through a scoped indexer
- [x] Verify Jellyfin discovers a newly imported movie without a manual refresh
- [x] Verify the confined Jellyfin bootstrap helper on the Pi with existing and clean state
- [x] Adopt the pinned Nixflix revision with native Bazarr and record the confinement decision in ADR 0002
- [x] Define the SD pilot storage layout and the migration boundary for the USB 3 HDD
- [x] Apply the storage paths and verify service users, groups and permissions across the full stack
- [x] Activate the temporary Jellyfin SD pilot and verify encrypted credentials, library paths and loopback listening
- [x] Inventory and format the dedicated USB media partition as ext4
- [x] Declare the candidate USB mount and gate Jellyfin and media directory initialization on it
- [x] Measure the workload and declare any needed storage mounts, swap or tuning (measured; no additional mount, swap or tuning declared for this workload, USB candidate remains pending SMART)
- [x] Configure Jellyfin libraries, Arr connections, Seerr, download client and indexes from declarative configuration
- [x] Configure Recyclarr/TRaSH baseline and Bazarr integration (synced and connected on the Pi; `WEBDL-1080p` minimum relaxed for the authorized sample)
- [x] Verify backups cover state and configuration; document operational procedures (encrypted state archive tested; restore drill remains M6)

Done when: a rebuild preserves state, a request can flow to an authorized source and authorized media appears in Jellyfin without manual UI wiring.

### M5 — Languages, quality profiles and subtitles

Status: Done (2026-12-27)

Depends on: M4

Outcome: movies and series can be acquired and played with the intended language, quality and subtitle preferences.

- [x] Design per-request VF, VOSTFR, MULTI and VFF/VFQ selection around verified Seerr/Arr capabilities
- [x] Define custom formats, quality profiles and quality/resolution rules
- [x] Configure Bazarr language profiles and automatic subtitle retrieval
- [x] Configure Jellyfin playback/subtitle preferences where appropriate
- [x] Verify Direct Play on representative clients and low-power hardware (Big Buck Bunny DirectPlay verified; VOSTFR Chromecast and VF Safari play direct video/audio with MKV→MP4 container remux)
- [x] Document the workflow and its limitations

Done when: a user can choose the language preference per request and the resulting acquisition, subtitles and playback match the chosen profile.

### M6 — Observability, backups and recovery

Status: Done (2026-12-27)

Depends on: M2–M5

Outcome: the homelab can be monitored lightly, backed up and restored after failure.

- [x] Add lightweight temperature, disk and service-health checks
- [x] Configure encrypted offsite backups covering application state and host facts
- [x] Perform and document a restore drill
- [x] Record disaster-recovery steps

Done when: a restore drill succeeds and monitoring detects a simulated failure. Verified on 2026-12-27 as generation 26: Bazarr failure detection rose from 1 to 3 errors and recovered; the R2 snapshot `42a450c1` restore drill passed with all 9 SQLite `quick_check` validations, service/API/library verification, reboot and WARP endpoint checks. See [observability and backups](docs/observability-and-backups.md#verification-results-2026-12-27).

### M7 — Future extensions

Status: Not started

Depends on: M6 or an explicit new requirement

Outcome: extend the homelab to additional services, x86-64 hosts or Proxmox without weakening the architecture.

- [ ] Add new hosts/services only when justified by a real need
- [ ] Validate architecture fit, resource impact, backups and security boundaries
