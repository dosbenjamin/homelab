# Roadmap

Updated: 2026-12-25

This file is the resumable source of truth for delivery status. Architecture and rationale live in `docs/` and the ADRs; do not duplicate them here.

## Resume here

- Current milestone: M0 — Repository bootstrap and architecture (done)
- Current task: M1 — `homelab-pi` SD-card image built on the Mac through the Linux builder; the final copy/checksum steps were made portable for macOS, so rerun the script to retrieve the image and proceed to flash/boot test
- Next milestone: M1 — Hardware inventory and NixOS installation
- Blockers: flash/boot verification and first-boot hardware inventory (RAM and exact board revision) are pending
- Next action: rerun `./scripts/build-install-image.sh homelab-pi ~/Downloads` and verify its SHA-256 checksum; then flash the SD card (with approval) and verify headless LAN SSH access
- Last validation: `./scripts/validate.sh` passed on 2026-12-25 (aarch64-linux built, including `nixosConfigurations.homelab-pi` evaluation); the `homelab-pi` SD-card image built successfully on the Mac Linux builder; image not yet flashed or boot-tested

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

Status: In progress — host configuration and image built; flash/boot verification pending

Outcome: the Raspberry Pi runs NixOS with a reproducible, verified installation path and temporary key-based provisioning access on the private network.

- [ ] Complete host inventory (hostname `homelab-pi`, Raspberry Pi 4, SD-card boot and Ethernet recorded; RAM and exact board revision pending)
- [x] Record admin user, temporary provisioning SSH public key, timezone and locale
- [x] Add `hosts/homelab-pi` using the base module, SD-card boot, Ethernet DHCP, SSH hardening and temporary provisioning access
- [x] Choose host-specific images built from the flake for fresh installs (ADR 0006)
- [x] Add `scripts/build-install-image.sh` to fetch pinned NixOS inputs as needed and build the configured host image without embedding secrets
- [x] Verify the pinned NixOS 26.11 `sd-card` image includes Raspberry Pi 4 support (U-Boot, Pi 4 DTBs, generic kernel and extlinux); boot test still required
- [x] Configure a Linux builder for building the `aarch64-linux` image from macOS
- [x] Build the configured `homelab-pi` SD-card image on macOS through the Linux builder
- [ ] Flash and boot-test the configured image on the exact Pi model and storage medium, including headless first-boot LAN provisioning
- [ ] Install NixOS and verify boot and generation rollback
- [ ] Verify temporary key-based SSH provisioning access on the LAN/private path
- [ ] Record installation and recovery notes

Done when: the host boots the declared system, rollback has been tested, and installation facts are captured in `hosts/` and docs. No image is generated with assumed hardware facts.

### M2 — Host foundation

Status: Not started

Depends on: M1

Outcome: host-specific composition with reliable storage, private networking and a minimal security baseline.

- [ ] Compose the host configuration using the base module, setting `networking.hostName` from the recorded inventory
- [ ] Configure declarative storage mounts and host-appropriate tuning only after measurement
- [ ] Configure firewall defaults, SSH hardening and admin users
- [ ] Enable only services with an immediate purpose
- [ ] Test build/deploy path and rollback on the real host

Done when: the host configuration evaluates, rebuilds safely and can be rolled back; tuning decisions reference measured hardware facts.

### M3 — Secrets and private remote access

Status: Not started

Depends on: M2

Outcome: sops-nix/age is operational and the homelab is reachable privately through the existing Cloudflare Zero Trust organisation.

- [ ] Provision host age recipient and recovery recipient; document host key backup
- [ ] Provision the host age private key and Cloudflare tunnel credentials on the host outside Git and outside install images
- [ ] Add sops-nix and encrypt the first secrets
- [ ] Audit existing Cloudflare tunnels, routes, WARP profiles and CIDR overlap
- [ ] Choose a dedicated homelab tunnel or a verified existing tunnel and document the Cloudflare-side changes; decide whether infrastructure targets need a separate connector
- [ ] Configure `cloudflared` and narrowly scoped private route(s) for web panels and pages only, with encrypted credentials
- [ ] Configure Cloudflare Access for Infrastructure for SSH (SSH CA trust, device client, Access policies, audit logging) with separate targets/policies, and remove temporary provisioning keys
- [ ] Document and test a non-public break-glass administration path
- [ ] Validate access from one enrolled device without opening public ports
- [ ] Decide how Jellyfin remote video is handled after measuring the private path

Done when: secrets decrypt only on the host, a test device reaches the web panels and pages over WARP without broad LAN exposure, public hostnames or inbound ports, and SSH administration plus break-glass recovery have been tested.

### M4 — Declarative media stack

Status: Not started

Depends on: M2, M3

Outcome: Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, Bazarr, Recyclarr and an authorized download client are installed and interconnected from Git.

- [ ] Time-box the Nixflix aarch64/NixOS 26.11 compatibility spike from ADR 0002
- [ ] Accept or reject Nixflix and record the result; use native modules plus a thin reconciliation layer if needed
- [ ] Define storage layout, service users/groups and permissions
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
