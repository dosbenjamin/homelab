# Architecture

## Status and scope

The Raspberry Pi 4 runs the declared NixOS host configuration on its
29.7 GiB SD card with Ethernet DHCP on `end0`. Remote rebuilds and rollback
have been verified. The active system uses a default-deny firewall and
Cloudflare Access for Infrastructure for SSH. The provisioning image uses
direct SSH to the Pi's current LAN address with a dedicated key. Operational
procedures are in [installation and recovery](installation-and-recovery.md).

The homelab is personal infrastructure. The automated media center is its first use case; additional services, x86-64 hosts and virtual machines may follow. The architecture should stay small and grow only when a real requirement appears.

## Principles

- NixOS with Nix Flakes; Git is the source of truth and `flake.lock` pins dependencies.
- Reuse comes from small NixOS modules; hosts supply hardware, network, identity and secrets.
- Prefer native NixOS services. Use containers only for a concrete compatibility or maintenance benefit; do not introduce Kubernetes.
- Declare configuration where possible. Where an application only exposes an API, use idempotent reconciliation rather than undocumented state.
- Keep declarative configuration separate from persistent application state and media data.
- Optimise for low-power ARM64 hardware first, without assuming capabilities that have not been verified.
- Prefer direct play for media. Avoid relying on transcoding on the Raspberry Pi.
- Only use authorized media sources.

## Repository layers

```text
hosts/      Machine-specific composition and hardware facts (added when a real host exists)
modules/    Reusable NixOS modules
packages/   Custom packages (only when needed)
secrets/    Encrypted sops manifests
docs/       Architecture, ADRs and operational documentation
scripts/    Validation and operational tooling
tests/      Evaluation checks and, later, integration tests
```

The active tunnel credential is encrypted under `secrets/`. Empty future directories are not created.

Rules for reusable modules:

- No hostnames, IP addresses, usernames, SSH keys, credentials, hardware assumptions or absolute host-specific paths.
- Host-specific identity, including `networking.hostName`, is defined in the host configuration from the recorded inventory; reusable modules do not set a default hostname.
- Expose settings as module options when a value legitimately varies between hosts. Avoid wrapping trivial options in a new abstraction until a second use exists.
- Keep the base module limited to settings that are safe and useful on every host.

### Current base module

`modules/base` only configures Nix daemon hygiene: Flakes, store optimisation, bounded garbage collection and wheel-group Nix daemon trust so Mac administrators can copy closures for remote deployment. `tests/base-eval.nix` is an evaluation-only fixture, not a deployable host. Boot, storage, networking, SSH, users and temporary provisioning access for `homelab-pi` live in `hosts/homelab-pi`; they move into reusable modules only when a second host has the same need. The Pi configuration uses sops-nix for the shared tunnel and media service credentials.

## NixOS and dependency management

- The primary nixpkgs pin is `nixos-26.11`.
- `treefmt-nix` is pinned as a tooling input and follows the same nixpkgs pin.
- `flake.lock` is committed. Updating inputs is a deliberate change validated before deployment.
- Build closures on a more capable matching-architecture machine where possible; the Pi should not be a primary build machine.
- Fresh installs use a host-specific image built from the flake with `scripts/build-install-image.sh`; Nix fetches pinned NixOS inputs automatically if they are not cached, and images contain only public declarative configuration. Never embed secrets or host private keys. Building an `aarch64-linux` image from macOS requires a configured Linux builder. See [ADR 0006](decisions/0006-install-images-from-flake.md).
- NixOS generations provide system rollback, but they are not a backup of application state or media.

## Networking and private remote access

The default posture is private access, not public hosting.

- The existing Cloudflare Zero Trust organisation is reused; a new organisation is not created.
- End-user devices use WARP (Cloudflare One Client) enrolled in that organisation.
- A `cloudflared` connector runs on the homelab host or another host that can reach the homelab LAN, and connects outward to Cloudflare.
- The private web routes are scoped to web panels and pages (Jellyfin, Seerr, Arr/Bazarr UIs and similar HTTP services). Privileged SSH uses a separate Access for Infrastructure target on the same tunnel. WARP is the client on-ramp and the tunnel is the server-side connector.
- The homelab should normally use a dedicated tunnel in the existing organisation so its routes and credentials have a clear blast radius. An existing tunnel may be reused only if it already runs on the Pi or can correctly reach the homelab network.
- Do not publish a broad LAN CIDR route by default. Prefer exact private hostnames, or narrowly scoped routes and a local reverse proxy where hostname routing is unavailable.
- Before adding anything, audit existing tunnels and routes for ownership, reachability and CIDR overlap. Changes to shared WARP device profiles or split tunnels must be additive and tested on one device first.
- WARP enrollment and device revocation are part of the security boundary. Application authentication remains enabled; Cloudflare Access or Gateway policies add controls where applicable but do not replace application auth.

### Access for Infrastructure

Cloudflare Access for Infrastructure is used for privileged SSH and supported infrastructure administration. The infrastructure target and the private web route have separate addresses and access controls. Web panels and pages use application authentication.

- The Cloudflare One Client is required on administrator devices; Access policies use the existing identity provider, with MFA and device posture where available.
- Prefer short-lived SSH certificates issued through Access for Infrastructure instead of long-lived SSH keys. The target SSH daemon trusts the Cloudflare SSH CA, and Unix principals and Access policies are kept minimal.
- Access to target ports, protocols and Unix users is restricted to what each administrator needs, and sessions are auditable through Cloudflare logs.
- Browser-rendered terminals are optional and should only be enabled if needed.
- Access for Infrastructure and the private web route share the `Homelab Pi` connector. See [ADR 0004](decisions/0004-private-remote-access.md).
- Application access to Jellyfin, Seerr or the Arr services remains governed by their own authentication; infrastructure access policies do not replace it.
- The break-glass procedure uses physical access and a separate provisioning SD card. A live recovery drill is still pending. See [installation and recovery](installation-and-recovery.md#physical-ssh-recovery).
- The SSH server and access policies are part of the host's configuration-as-code where supported; Cloudflare-side target, policy and CA configuration is documented as external control-plane state.

### Addresses and service binding

For web panels and pages, a private route can use a private IP/CIDR or, where the account and client support it, a private hostname.

- With a CIDR route, the service or reverse proxy must listen on the destination address and be reachable by the connector. On the Pi, the local connector reaches the dedicated Jellyfin address on loopback.
- With hostname routing, an ingress rule can forward a private hostname to a loopback service and avoid exposing the LAN address. Which mode is used depends on the verified Cloudflare features and the chosen network design.
- Direct LAN access should stay local when the client is on site; split tunnels need to avoid unnecessary hairpin traffic.
- Routes and targets for Access for Infrastructure follow Cloudflare's infrastructure-target routing requirements; they are not opened as generic SSH routes for the LAN.

### Boundary with Cloudflare configuration

Tunnel connectors, local bindings, service configuration, firewall rules and encrypted credentials are managed on the Pi. Cloudflare-side resources (the tunnel object, private routes, WARP split tunnels and enrollment settings) live in Cloudflare's control plane and are not expressed in Nix.

Record Cloudflare-side changes in the repository documentation. Introduce OpenTofu/Terraform or another declarative control-plane layer only if the operational benefit justifies the extra state and secrets.

### Jellyfin and video traffic

Cloudflare documents that its restriction on delivering video with Cloudflare does not apply to private network routes, which may be used for high-traffic workloads such as media servers. Direct LAN playback is still preferred to avoid remote bandwidth use and dependency; before relying on remote Jellyfin streaming, measure throughput on the private path and revisit if performance or terms change. This is not a bootstrap blocker.

### SSH

SSH administration is mediated by Cloudflare Access for Infrastructure using short-lived certificates. SSH is scoped to the infrastructure target's dedicated loopback address. Password authentication and direct root login are disabled. The SSH daemon trusts only the Cloudflare SSH CA, with a documented offline break-glass path that does not expose SSH publicly.

The provisioning image enables temporary key-based SSH on the private LAN.
Connect directly to the current DHCP address with the provisioning key.
After restoring the host identity and activating the normal generation, use
the Access target from an enrolled WARP client. The
[installation procedure](installation-and-recovery.md) documents both paths.

No public SSH port is opened by default.

## Secrets

- sops-nix with age encrypts secret values in the repository.
- Host age private keys and decrypted secret files never enter Git. The Pi uses a dedicated age identity, with backup and recovery documented in the [age identity procedure](installation-and-recovery.md#age-identities-and-recovery).
- Generated install images exclude host age private keys, Cloudflare tunnel credentials and other secrets; those are provisioned after boot outside Git.
- API keys, service credentials and Cloudflare tunnel credentials are injected from files or systemd credentials; they are not placed in the Nix store as plaintext values.
- The Pi identity can be restored from its passphrase-encrypted backup. Its public recipient is the sole SOPS recipient for Pi secrets. See [ADR 0003](decisions/0003-secrets-management.md).

## Storage and state

- Declarative NixOS configuration and persistent application state are separate. A rebuild must not erase state, and GC must not remove it.
- NixOS-managed state and application databases should live on reliable local storage, preferably SSD/NVMe. Media can live on larger, slower storage.
- Downloads and final media should be on the same filesystem so hardlinks and atomic moves work. Concrete paths are host configuration, not module constants.
- Exact filesystems, mounts, swap/zram and tuning are selected after seeing the hardware and measuring the workload. No universal sysctl, overclocking or filesystem tuning is applied by default.
- Backups are independent of NixOS generations and cover application state and configuration needed to rebuild the system.

### Pi media pilot storage

The pilot uses the existing SD root filesystem. Keep persistent application
state under `/var/lib/homelab-media`, with service-specific directories.
Native Recyclarr keeps its state under `/var/lib/recyclarr`. Reserve
`/srv/homelab-media` for the data intended to move to external storage:
`downloads/` holds incoming files and `library/movies/` and `library/tv/`
hold the Jellyfin libraries. Downloads and both libraries share one
filesystem so import can use hardlinks and atomic moves. The pilot uses
small authorized samples while disk usage is measured.

When the USB 3 HDD is connected, inventory the device and filesystem before
declaring a mount. Stop media services, copy the media tree together while
preserving ownership and hardlinks, and verify the copy before mounting the
drive at `/srv/homelab-media`. Application state can be migrated separately
if the later storage plan calls for it.

## Media stack

The validated orchestration is declared in the
[permanent media configuration](media-stack.md) (`homelab-pi-media`) and is
active on the Pi. The temporary test fixtures have been retired; the USB
candidate remains a separate output. The Jellyfin web client additionally uses
the declaratively packaged Abyss theme and Spotlight add-on; see
[ADR 0007](decisions/0007-jellyfin-abyss-theme.md) and the
[theme configuration](media-stack.md#jellyfin-theme-abyss). It is active on the
Pi as generation 13; see the
[theme verification](media-stack.md#abyss-theme-verification-2026-12-26).

The orchestration decision is recorded in [ADR 0002](decisions/0002-media-stack-orchestration.md):

- native NixOS modules as the substrate;
- Nixflix pinned to the revision tested on ARM64 NixOS 26.11 for Jellyfin libraries, Seerr and Arr interconnection;
- native modules for gaps such as Bazarr, plus a small repository-owned reconciliation layer only if a capability is missing;
- do not use Nixarr or mix it with Nixflix.

Per-request language selection (VF, VOSTFR, MULTI, with VFF/VFQ distinguished) is not provided reliably by stock Seerr. The design combines Radarr/Sonarr custom formats and profiles, language-aware acquisition, Bazarr subtitle profiles and a request mechanism that can carry the language choice. M5 implements two 1080p profiles, `VOSTFR 1080p` (Seerr default) and `VF 1080p` (VFF/VF2 preferred over VFQ), via TRaSH French guide definitions; see [ADR 0008](decisions/0008-language-profiles.md). MULTi.VO, 4K and duplicate Seerr server entries are out of scope for now.

## Operations, backup and recovery

- Configuration changes are reviewed and validated in Git, then deployed deliberately.
- NixOS generations provide rollback of the system closure; application state needs separate backups.
- Lightweight monitoring uses a WARP-only Homepage dashboard, repository-owned systemd health checks and a local status endpoint; no heavy observability stack is assumed. Optional Telegram alerts cover errors and immediate backup failures; a separate deterministic Telegram bot handles media requests, status and localized search fallback with Seerr as the official request tracker. See [observability and backups](observability-and-backups.md), [ADR 0011](decisions/0011-observability-and-backups.md), [ADR 0012](decisions/0012-telegram-error-notifications.md), [ADR 0014](decisions/0014-deterministic-telegram-media-bot.md) and the [media stack configuration](media-stack.md).
- Restic sends encrypted application state (`/var/lib/homelab-media` and `/var/lib/recyclarr`) to a private Cloudflare R2 bucket, with a short local staging snapshot to keep SQLite-backed application state consistent. The media library and downloads are not backed up.
- The Restic password and Pi age identity recovery material stay recoverable outside the Pi. Backups must be tested with a restore drill; disaster-recovery steps and current drill status are in [observability and backups](observability-and-backups.md).

## Premature choices

Do not add by default: a container runtime, Kubernetes, ZFS, overclocking, generic kernel/sysctl tuning, PostgreSQL for every service, a heavy monitoring stack, or a second remote-access system. Each needs a measured requirement and a recorded trade-off.
