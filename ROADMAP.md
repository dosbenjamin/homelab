# Roadmap

Updated: 2026-12-26

This file is the resumable source of truth for delivery status. Architecture and rationale live in `docs/` and the ADRs; do not duplicate them here.

## Resume here

- Current milestones: M3 — Secrets and private remote access, and M4 — Declarative media stack.
- Current task: prepare the permanent media configuration after selecting Nixflix. See [ADR 0002](docs/decisions/0002-media-stack-orchestration.md).
- Blockers: the pilot uses the SD card. The USB 3 HDD migration follows once the stack is configured. Encrypted media credentials, a scoped indexer and the private web trial are pending.
- Next action: wire encrypted Jellyfin credentials for the SD pilot using the [planned storage paths](docs/architecture.md#pi-media-pilot-storage).
- Last validation: the confined Jellyfin helper passed on existing and clean Pi state. On clean state it requested a restart, Jellyfin injected the key, and both Jellyfin and Seerr became ready with zero failed units. The baseline was restored, the clean test mounts were removed, and a fresh SSH check reported zero failed units. The storage inventory found 22 GiB available on the SD root filesystem and no additional attached disk.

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
- [x] Encrypt the web tunnel token and configure runtime delivery through sops-nix
- [x] Pin sops-nix and configure the Pi to use its dedicated age identity
- [x] Verify first secret decryption and local connector activation on the Pi
- [x] Verify connector connectivity in Cloudflare during temporary activation
- [x] Activate the tested generation persistently
- [x] Inventory existing tunnels, routes and the WARP profile. Four non-overlapping server routes in the default virtual network use external VPS connectors.
- [x] Verify routing and CIDR overlap for the temporary web destination from the enrolled Mac
- [x] Retrieve a private HTTP page over WARP, verify SSH is unreachable on that route, and remove the temporary route
- [x] Select dedicated Pi tunnels for web and Access for Infrastructure and record the design
- [ ] Configure `cloudflared` and narrowly scoped private route(s) for web panels and pages only, with encrypted credentials
- [x] Activate Access-only SSH with a separate infrastructure target and remove the temporary key from the normal generation
- [x] Verify Access audit logging for a successful SSH session
- [ ] Validate access from one enrolled device without opening public ports
- [ ] Decide how Jellyfin remote video is handled after measuring the private path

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
- [ ] Verify API wiring immediately after an in-place restart and an automated authorized acquisition through a scoped indexer
- [x] Verify the confined Jellyfin bootstrap helper on the Pi with existing and clean state
- [x] Adopt the pinned Nixflix revision with native Bazarr and record the confinement decision in ADR 0002
- [x] Define the SD pilot storage layout and the migration boundary for the USB 3 HDD
- [ ] Apply the storage paths and verify service users, groups and permissions
- [ ] Measure the workload and declare any needed storage mounts, swap or tuning
- [ ] Configure Jellyfin libraries, Arr connections, Seerr, download client and indexes from declarative configuration
- [ ] Configure Recyclarr/TRaSH baseline and Bazarr integration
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
