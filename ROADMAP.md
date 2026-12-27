# Roadmap

Updated: 2026-12-27

This file is the resumable source of truth for delivery status. Architecture and rationale live in `docs/` and the ADRs; do not duplicate them here.

## Resume here

- Current milestones: M3 — Secrets and private remote access (physical recovery check only), and M5 — Languages, quality profiles and subtitles.
- Current task: M4 is complete. The [production media stack](docs/media-stack.md#verified-on-pi-2026-12-26) is active on the Pi as `homelab-pi-media` with encrypted credentials, declarative wiring, authorized public indexers and verified encrypted state backup. The Jellyfin Abyss theme and Spotlight are deployed as generation 13, verified live and visually confirmed after a hard refresh. M5 is in progress with scope confirmed: two 1080p profiles (`VOSTFR` by default, `VF` with VFF preferred as the alternative), public/free indexers only, free subtitle providers without accounts and a single Seerr user. Seerr is now exposed on the dedicated loopback address `10.201.0.3:5055` and reachable over WARP; see the [Seerr private route verification](docs/media-stack.md#seerr-private-route). The authorized public/free Prowlarr indexers are configured and validated (`YTS`, `Torrent9`, `The Pirate Bay`, `LimeTorrents`, plus `EZTV` via FlareSolverr); `1337x` is excluded by the Pi's DNS block and the Big Buck Bunny test indexer was retired; see the [public indexers verification](docs/media-stack.md#public-indexers-verification-2026-12-26). The French `VOSTFR 1080p` (Seerr default) and `VF 1080p` (VFF/VF2 preferred over VFQ) profiles are synced by Recyclarr for Radarr and Sonarr and wired as Seerr defaults; see [ADR 0008](docs/decisions/0008-language-profiles.md) and the [language profiles verification](docs/media-stack.md#language-profiles-verification-2026-12-26). Subtitles are configured: Bazarr uses the encrypted API key, free providers (`soustitreseu`, `subf2m`, `subvault`, `embeddedsubtitles`, `tvsubtitles`, `bsplayer`, `yifysubtitles`) and the `Français (VOSTFR/VF)` profile with existing items backfilled; Jellyfin's `admin` user uses `fra`/`Smart`; see the [subtitles verification](docs/media-stack.md#subtitles-verification-2026-12-26) and [Seerr workflow](docs/media-stack.md#choosing-vostfr-or-vf-in-seerr).
- Blockers: physical recovery still needs a live check. The USB media candidate still needs its media-writer mount gating and closure rebuild before cutover. Brazil is downloaded but Radarr holds its import in `importPending` (`Not enough free space` on the 7.4 GiB free SD) until the migration frees space.
- Next action: improve `homelab-pi-jellyfin-usb` to gate every media writer on the USB mount, rebuild it, stop writers and migrate `/srv/homelab-media` to the USB partition, activate the candidate and verify Brazil imports plus Bazarr/Jellyfin subtitles and Direct Play; then apply the validated local/network plan (single WARP web IP `10.201.0.2` for Jellyfin `:8096` + Seerr `:5055`, Jellyfin LAN listener on `end0` TCP 8096, DHCP reservation for `192.168.0.59`), verify physical recovery, and reboot the Pi so the active generation becomes booted.
- Last validation: `./scripts/validate.sh` passed on macOS (flake checks for `homelab-pi`, `homelab-pi-media` and `homelab-pi-jellyfin-usb`; Linux-only checks skipped; whitespace check) after the subtitle change. The `homelab-pi-media` closure `/nix/store/czglif0n2g6j3b4qh3xlj2jslq84q92y-nixos-system-homelab-pi-26.11.20261223.a70507a` built on the Linux builder and was deployed as generation 21: `bazarr.service`, `bazarr-subtitles.service`, `jellyfin-subtitle-preferences.service`, all readiness targets and the connector active with no failed units; Bazarr has the single French profile, French enabled, seven providers `Good`, defaults set to profile 1 and the existing movie backfilled; Jellyfin `admin` returns `fra`/`Smart`. Generation 20 `/nix/store/pl179fv3jhi623r07qlypv3m1jlpq79c-nixos-system-homelab-pi-26.11.20261223.a70507a` is the previous rollback, with generation 13 `/nix/store/5836asf4xmbzdkypxpcsracnb16if31p-nixos-system-homelab-pi-26.11.20261223.a70507a` still booted until reboot. End-to-end VOSTFR/VF acquisition and subtitle playback remain to be verified with real requests.
- Storage preflight: ext4 reports clean and never mounted, the USB link negotiated 5 Gbit/s, and SMART shows no reallocated, pending or uncorrectable sectors (`PASSED`; 56,635 power-on hours at the completed extended test). The short offline test, a full read-only `badblocks` pass (0 bad blocks, 1.8 TiB read) and the extended offline SMART test all completed without error on 2026-12-27. See the [migration procedure](docs/media-stack.md#usb-media-migration) for the test details and mount settings.
- USB candidate validation: `homelab-pi-jellyfin-usb` extends the production media configuration; it must be updated to gate all media writers on the mount and rebuilt against the current M5 configuration before activation.
- Playback validation: the operator reported smooth playback of Big Buck Bunny from the enrolled client, and Jellyfin reported `DirectPlay` for the live session.
- Tunnel naming: the deployed production generation uses `cloudflared-homelab-pi` for the shared connector and its encrypted token; legacy `cloudflared-ssh` is stopped and inactive and no unused local connector remains.
- USB cutover preflight: the disk is validated and unmounted. A short offline test passed on 2026-12-26 21:04 CET; a read-only `badblocks` scan (`badblocks -b 4096 -sv`) completed on 2026-12-27 00:40 CET with `Pass completed, 0 bad blocks found`; and the extended offline SMART test completed without error at 2026-12-27 04:26:55 CET (`Completed without error`, `PASSED`, zero reallocated/pending/uncorrectable sectors). The Intenso enclosure previously aborted the extended test at 90% remaining unless SMART status was polled every 60 s; the successful run used `smart-long-keepalive.service` polling. Daaaaaalí! (VF) was imported on 2026-12-26 20:45 CET; Brazil (VOSTFR) finished downloading at 100% but Radarr holds it in `importPending` (`Not enough free space`) until migration frees SD space. `rsync` is available.
- Theme output: the Jellyfin web client uses the pinned Abyss theme and Spotlight from `hosts/homelab-pi/jellyfin-abyss.nix` plus an idempotent admin display-preferences service; see [ADR 0007](docs/decisions/0007-jellyfin-abyss-theme.md), the [media stack configuration](docs/media-stack.md#jellyfin-theme-abyss) and the [theme verification](docs/media-stack.md#abyss-theme-verification-2026-12-26). It is active on the Pi in generation 21 and booted in generation 13 until reboot, and was visually verified after a hard refresh.
- Permanent media output: `homelab-pi-media` is deployed and active on the Pi with the full Nixflix stack, native Bazarr, encrypted service credentials in `secrets/media-stack.json`, shared storage permissions, loopback-only interfaces, Recyclarr's default 1080p baseline, Bazarr's Radarr/Sonarr connections and the authorized public/free Prowlarr indexers (`YTS`, `Torrent9`, `The Pirate Bay`, `LimeTorrents`, and `EZTV` through FlareSolverr). Jellyfin library paths are deduplicated, Seerr is reachable on the private web route `10.201.0.3:5055` and defaults to the French `VOSTFR 1080p` profile, and Bazarr/Jellyfin use the single `Français (VOSTFR/VF)` subtitle profile and `fra`/`Smart` user preference. The temporary pilot and acquisition test outputs, fixtures and Pi state were retired; the encrypted state backup and workload measurement remain verified in the [media stack configuration](docs/media-stack.md#verified-on-pi-2026-12-26).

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
- [x] Verify backups cover state and configuration; document operational procedures (encrypted state archive tested; restore drill remains M7)

Done when: a rebuild preserves state, a request can flow to an authorized source and authorized media appears in Jellyfin without manual UI wiring.

### M5 — Languages, quality profiles and subtitles

Status: In progress (2026-12-26)

Depends on: M4

Outcome: movies and series can be acquired and played with the intended language, quality and subtitle preferences.

- [x] Design per-request VF, VOSTFR, MULTI and VFF/VFQ selection around verified Seerr/Arr capabilities
- [x] Define custom formats, quality profiles and quality/resolution rules
- [x] Configure Bazarr language profiles and automatic subtitle retrieval
- [x] Configure Jellyfin playback/subtitle preferences where appropriate
- [ ] Verify Direct Play on representative clients and low-power hardware
- [x] Document the workflow and its limitations

Done when: a user can choose the language preference per request and the resulting acquisition, subtitles and playback match the chosen profile.

### M6 — AI media assistant

Status: Not started

Depends on: M4, M5

Outcome: an unprivileged conversational assistant can perform scoped media tasks through narrow tools.

- [ ] Evaluate official Codex SDK/CLI/MCP options, authentication, subscription limits, unattended execution and ARM64 support
- [ ] Define the narrow tool interface and authorization model
- [ ] Deploy the assistant with no root, unrestricted shell or infrastructure-secret access
- [ ] Test discovery, requests, language/quality selection, subtitle actions, status and recommendations
- [ ] Document operational and security boundaries

Done when: the assistant completes the required media tasks through scoped tools and a security review confirms it cannot manage infrastructure or read secrets.

### M7 — Observability, backups and recovery

Status: Not started

Depends on: M2–M5

Outcome: the homelab can be monitored lightly, backed up and restored after failure.

- [ ] Add lightweight temperature, disk and service-health checks
- [ ] Configure encrypted offsite backups covering application state and host facts
- [ ] Perform and document a restore drill
- [ ] Record disaster-recovery steps

Done when: a restore drill succeeds and monitoring detects a simulated failure.

### M8 — Future extensions

Status: Not started

Depends on: M7 or an explicit new requirement

Outcome: extend the homelab to additional services, x86-64 hosts or Proxmox without weakening the architecture.

- [ ] Add new hosts/services only when justified by a real need
- [ ] Validate architecture fit, resource impact, backups and security boundaries
