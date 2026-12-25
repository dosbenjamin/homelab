# Architecture

## Status and scope

This document describes the target architecture and the constraints that apply now. The repository contains the initial `hosts/homelab-pi` configuration for a Raspberry Pi 4 Model B Rev 1.1 with 4 GiB RAM, SD-card boot and `end0` Ethernet DHCP. The configured image has been built, flashed and booted, temporary LAN SSH provisioning access is verified, and remote NixOS rebuilds from the Mac with generation rollback are verified. The M2 host baseline declares a default-deny firewall, `end0`-only temporary SSH with hardening, a locked admin password and no speculative storage or tuning; the baseline is active on the Pi and rollback has been verified. No service is deployed yet; storage layout is recorded (29.7 GiB SD card) and hardware-specific tuning decisions remain open. Operational procedures are in [installation-and-recovery.md](installation-and-recovery.md).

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

The web tunnel credential is encrypted under `secrets/`. Empty future directories are not created.

Rules for reusable modules:

- No hostnames, IP addresses, usernames, SSH keys, credentials, hardware assumptions or absolute host-specific paths.
- Host-specific identity, including `networking.hostName`, is defined in the host configuration from the recorded inventory; reusable modules do not set a default hostname.
- Expose settings as module options when a value legitimately varies between hosts. Avoid wrapping trivial options in a new abstraction until a second use exists.
- Keep the base module limited to settings that are safe and useful on every host.

### Current base module

`modules/base` only configures Nix daemon hygiene: Flakes, store optimisation, bounded garbage collection and wheel-group Nix daemon trust so Mac administrators can copy closures for remote deployment. `tests/base-eval.nix` is an evaluation-only fixture, not a deployable host. Boot, storage, networking, SSH, users and temporary provisioning access for `homelab-pi` live in `hosts/homelab-pi`; they move into reusable modules only when a second host has the same need. M3 adds sops-nix and the web tunnel credential to the Pi configuration.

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
- The tunnel's private network routes are scoped to the media center's web panels and pages (Jellyfin, Seerr, Arr/Bazarr UIs and similar HTTP services); they are not a general-purpose route into the homelab LAN. WARP is the client on-ramp; the tunnel is the server-side connector. Neither alone provides the full path.
- The homelab should normally use a dedicated tunnel in the existing organisation so its routes and credentials have a clear blast radius. An existing tunnel may be reused only if it already runs on the Pi or can correctly reach the homelab network.
- Do not publish a broad LAN CIDR route by default. Prefer exact private hostnames, or narrowly scoped routes and a local reverse proxy where hostname routing is unavailable.
- Before adding anything, audit existing tunnels and routes for ownership, reachability and CIDR overlap. Changes to shared WARP device profiles or split tunnels must be additive and tested on one device first.
- WARP enrollment and device revocation are part of the security boundary. Application authentication remains enabled; Cloudflare Access or Gateway policies add controls where applicable but do not replace application auth.

### Access for Infrastructure

Cloudflare Access for Infrastructure is used for privileged SSH and supported infrastructure administration. It is separate from the web tunnel's private network routes; web panels and pages remain governed by their own application authentication.

- The Cloudflare One Client is required on administrator devices; Access policies use the existing identity provider, with MFA and device posture where available.
- Prefer short-lived SSH certificates issued through Access for Infrastructure instead of long-lived SSH keys. The target SSH daemon trusts the Cloudflare SSH CA, and Unix principals and Access policies are kept minimal.
- Access to target ports, protocols and Unix users is restricted to what each administrator needs, and sessions are auditable through Cloudflare logs.
- Browser-rendered terminals are optional and should only be enabled if needed.
- Access for Infrastructure uses a dedicated Cloudflare Tunnel connector on the Pi, with separate credentials, targets and policies. See [ADR 0004](decisions/0004-private-remote-access.md).
- Application access to Jellyfin, Seerr or the Arr services remains governed by their own authentication; infrastructure access policies do not replace it.
- A break-glass administration path must be documented and tested before relying solely on Access for Infrastructure. It must not introduce a public SSH port. The mechanism is chosen during M3 (for example an offline recovery credential restricted to the private LAN, or local console access).
- The SSH server and access policies are part of the host's configuration-as-code where supported; Cloudflare-side target, policy and CA configuration is documented as external control-plane state.

### Addresses and service binding

For web panels and pages, a private route can use a private IP/CIDR or, where the account and client support it, a private hostname.

- With a CIDR route, the service or a local reverse proxy must listen on an address reachable in that private range. Services bound only to loopback are not reachable through a CIDR destination.
- With hostname routing, an ingress rule can forward a private hostname to a loopback service and avoid exposing the LAN address. Which mode is used depends on the verified Cloudflare features and the chosen network design.
- Direct LAN access should stay local when the client is on site; split tunnels need to avoid unnecessary hairpin traffic.
- Routes and targets for Access for Infrastructure follow Cloudflare's infrastructure-target routing requirements; they are not opened as generic SSH routes for the LAN.

### Boundary with Cloudflare configuration

Tunnel connectors, local bindings, service configuration, firewall rules and encrypted credentials are managed on the Pi. Cloudflare-side resources (the tunnel object, private routes, WARP split tunnels and enrollment settings) live in Cloudflare's control plane and are not expressed in Nix.

Record Cloudflare-side changes in the repository documentation. Introduce OpenTofu/Terraform or another declarative control-plane layer only if the operational benefit justifies the extra state and secrets.

### Jellyfin and video traffic

Cloudflare documents that its restriction on delivering video with Cloudflare does not apply to private network routes, which may be used for high-traffic workloads such as media servers. Direct LAN playback is still preferred to avoid remote bandwidth use and dependency; before relying on remote Jellyfin streaming, measure throughput on the private path and revisit if performance or terms change. This is not a bootstrap blocker.

### SSH

SSH administration is mediated by Cloudflare Access for Infrastructure using short-lived certificates, not long-lived user SSH keys. SSH is not exposed as a generic private-network route through the web tunnel. Password authentication and direct root login are disabled. The SSH daemon trusts only the Cloudflare SSH CA, with a documented offline break-glass path that does not expose SSH publicly. Cloudflare's implementation still requires a Cloudflare Tunnel connector on the server; the M3 design keeps web route scope and infrastructure targets/policies separate.

During installation and before M3, temporary key-based provisioning access is allowed on the private LAN only. The configured install image may include the corresponding public key so a headless first boot is reachable, but never the private key. Access for Infrastructure becomes the administration path in M3 after host secrets and tunnel credentials are provisioned outside Git, and the temporary provisioning access is then removed or disabled. Bringing Access for Infrastructure up on the very first boot would need an explicit flash-time or first-boot secret-provisioning path; it is not assumed.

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

## Media stack

No media service is installed in the bootstrap.

The provisional direction, subject to a spike recorded in ADR 0002, is:

- native NixOS modules as the substrate;
- Nixflix pinned as the orchestration layer for Jellyfin libraries, Seerr and Arr interconnection if it evaluates cleanly on aarch64 with NixOS 26.11;
- native modules for gaps such as Bazarr, plus a small repository-owned reconciliation layer only if a capability is missing;
- do not use Nixarr or mix it with Nixflix.

Per-request language selection (VF, VOSTFR, MULTI, with VFF/VFQ distinguished) is not provided reliably by stock Seerr. The design must combine Radarr/Sonarr custom formats and profiles, language-aware acquisition, Bazarr subtitle profiles and a request mechanism that can carry the language choice. That design belongs to milestone M5 and must not be assumed solved by installation alone.

## AI media assistant

The assistant is a later milestone and is architecturally separate from infrastructure automation.

- It runs as an unprivileged service, separate from root-owned host automation.
- It reaches media applications through narrow, explicitly defined tools or scoped APIs.
- It has no root access, no unrestricted shell and no infrastructure secret store access.
- Identity, authorization and the boundary between secrets and media APIs must be designed before selecting the model or integration.
- Evaluate official Codex integrations, authentication methods, subscription limits, unattended execution and ARM64 compatibility before choosing an implementation.

## Operations, backup and recovery

- Configuration changes are reviewed and validated in Git, then deployed deliberately.
- NixOS generations provide rollback of the system closure; application state needs separate backups.
- A backup design (for example Restic to an encrypted off-site target) must include application databases and the host-specific configuration needed to restore, and must be tested with a restore drill.
- Lightweight monitoring covers temperature, disk health/capacity and service health; no heavy observability stack is assumed.

## Premature choices

Do not add by default: a container runtime, Kubernetes, ZFS, overclocking, generic kernel/sysctl tuning, PostgreSQL for every service, a heavy monitoring stack, or a second remote-access system. Each needs a measured requirement and a recorded trade-off.
