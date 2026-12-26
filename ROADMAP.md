# Roadmap

Updated: 2026-12-26

This file is the resumable source of truth for delivery status. Architecture and rationale live in `docs/` and the ADRs; do not duplicate them here.

## Resume here

- Current milestones: M3 — Secrets and private remote access, and M4 — Declarative media stack.
- Current task: the permanent [media stack configuration](docs/media-stack.md) is declared in `homelab-pi-media` and awaits an approved deployment. It carries the validated acquisition path into encrypted production credentials, shared storage paths, loopback service wiring and Bazarr connections. See the [acquisition trial](docs/nixflix-pi-test.md#pi-acquisition-trial-results) and [ADR 0004](docs/decisions/0004-private-remote-access.md).
- Blockers: physical recovery still needs a live check. Neither extended SMART test completed through the current USB enclosure. No deployment approval has been given for `homelab-pi-media`.
- Next action: arrange the physical recovery test, verify an extended SMART test with a connection that supports it before USB migration, then with explicit approval deploy and verify `homelab-pi-media`: full-stack permissions, declarative connections, Recyclarr/Bazarr sync, workload measurement and the production authorized indexer scope.
- Last validation: `./scripts/validate.sh` passed on macOS (flake checks; Linux-only checks skipped), including evaluation of `homelab-pi-media` and the rebuilt acquisition fixture; the aarch64-linux formatting check passed on the Linux builder and the `homelab-pi-media` AArch64 closure built locally. The configuration was not activated. The live acquisition trial verified automatic Seerr-to-Jellyfin discovery and an in-place restart, then restored the previous baseline and verified fresh Access SSH, sudo and no failed units.
- Storage preflight: ext4 reports clean and never mounted, the USB link negotiated 5 Gbit/s, and SMART showed no reallocated, pending or uncorrectable sectors. The drive reported 56,616 power-on hours. See the [migration procedure](docs/nixflix-pi-test.md#usb-media-migration) for the extended test and mount settings.
- USB candidate validation: the flake evaluated and the ARM64 closure, formatting checks and base-module check built successfully. The USB closure also rebuilt with the renamed connector and has not been activated on the Pi.
- Playback validation: the operator reported smooth playback of Big Buck Bunny from the enrolled client, and Jellyfin reported `DirectPlay` for the live session.
- Tunnel consolidation validation: `nixos-rebuild test` activated the single-connector generation on the Pi. The connector restart interrupted the deployment's SSH session. A fresh Access SSH session then verified the active system, unchanged boot profile, working sudo, absent legacy connector and no failed units. Jellyfin health over WARP passed.
- Tunnel secrets: the active test generation exposes only the shared tunnel token. The obsolete web tunnel manifest was removed from the working tree.
- Tunnel naming: the candidate uses `cloudflared-homelab-pi` for the shared connector and its encrypted token. The rename awaits deployment.
- USB cutover preflight: both extended SMART tests were aborted by the host at 90% remaining. The disk stays unmounted. The Pi still has 22 GiB free on the SD, the media tree is 58 MiB, and `rsync` is available.
- Acquisition fixture: on 2026-12-26 the fresh fixture seeded `.ignore` placeholders, Prowlarr returned the approved item and zero unrelated results, Seerr triggered the automatic grab, download and hardlink import, and Jellyfin auto-discovered the movie 61 s after import with a matching stream hash. Wiring and single records survived an in-place restart. The previous baseline was restored and the fresh state retained. See the [trial results](docs/nixflix-pi-test.md#pi-acquisition-trial-results).
- Permanent media output: `homelab-pi-media` extends the SD Jellyfin pilot with the full Nixflix stack, native Bazarr, encrypted service credentials in `secrets/media-stack.json`, shared storage permissions, loopback-only interfaces, Recyclarr's default 1080p baseline and Bazarr's Radarr/Sonarr connections. Jellyfin library paths are deduplicated. The only declared indexer is the reviewed Big Buck Bunny definition shared with the acquisition fixture; no broader source is enabled. The encrypted state backup script and restore procedure are documented in the [media stack configuration](docs/media-stack.md). It is evaluated and built but not deployed.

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

Status: In progress (Nixflix selected)

Depends on: M2, M3

Outcome: Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, Bazarr, Recyclarr and an authorized download client are installed and interconnected from Git.

- [x] Evaluate and build the Nixflix stack with native Bazarr on aarch64/NixOS 26.11 ([ADR 0002](docs/decisions/0002-media-stack-orchestration.md#compatibility-spike-2026-12-26))
- [x] Run the temporary Pi trial and verify initial API wiring, service readiness and rollback ([results](docs/decisions/0002-media-stack-orchestration.md#temporary-pi-trial))
- [x] Create an encrypted backup of the stopped Pi test stack and Recyclarr state
- [x] Start the stack on an isolated restored copy and verify API wiring and rollback
- [x] Verify an authorized download, Seerr-to-Radarr request, manual Radarr import and Jellyfin original-stream delivery
- [x] Verify API wiring immediately after an in-place restart
- [x] Verify automated authorized acquisition and Radarr import through a scoped indexer
- [x] Verify Jellyfin discovers a newly imported movie without a manual refresh
- [x] Verify the confined Jellyfin bootstrap helper on the Pi with existing and clean state
- [x] Adopt the pinned Nixflix revision with native Bazarr and record the confinement decision in ADR 0002
- [x] Define the SD pilot storage layout and the migration boundary for the USB 3 HDD
- [ ] Apply the storage paths and verify service users, groups and permissions across the full stack
- [x] Activate the temporary Jellyfin SD pilot and verify encrypted credentials, library paths and loopback listening
- [x] Inventory and format the dedicated USB media partition as ext4
- [x] Declare the candidate USB mount and gate Jellyfin and media directory initialization on it
- [ ] Measure the workload and declare any needed storage mounts, swap or tuning
- [ ] Configure Jellyfin libraries, Arr connections, Seerr, download client and indexes from declarative configuration
- [x] Configure Recyclarr/TRaSH baseline and Bazarr integration (declarative configuration evaluated; live sync verification pending deployment)
- [ ] Verify backups cover state and configuration; document operational procedures

Done when: a rebuild preserves state, a request can flow to an authorized source and authorized media appears in Jellyfin without manual UI wiring.

### M5 — Languages, quality profiles and subtitles

Status: Not started

Depends on: M4

Outcome: movies and series can be acquired and played with the intended language, quality and subtitle preferences.

- [ ] Design per-request VF, VOSTFR, MULTI and VFF/VFQ selection around verified Seerr/Arr capabilities
- [ ] Define custom formats, quality profiles and quality/resolution rules
- [ ] Configure Bazarr language profiles and automatic subtitle retrieval
- [ ] Configure Jellyfin playback/subtitle preferences where appropriate
- [ ] Verify Direct Play on representative clients and low-power hardware
- [ ] Document the workflow and its limitations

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
