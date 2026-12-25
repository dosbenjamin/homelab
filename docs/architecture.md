# Architecture

## Status and scope

This document describes the target architecture and the constraints that apply now. The repository is at bootstrap stage: there is no host configuration, installation image or deployed service. Hardware-specific decisions remain open until the Raspberry Pi inventory is known.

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

Only `docs/`, `modules/`, `scripts/` and `tests/` currently have content. Empty future directories are not created.

Rules for reusable modules:

- No hostnames, IP addresses, usernames, SSH keys, credentials, hardware assumptions or absolute host-specific paths.
- Expose settings as module options when a value legitimately varies between hosts. Avoid wrapping trivial options in a new abstraction until a second use exists.
- Keep the base module limited to settings that are safe and useful on every host.

### Current base module

`modules/base` only configures Nix daemon hygiene: Flakes, store optimisation and bounded garbage collection. `tests/base-eval.nix` is an evaluation-only fixture, not a deployable host. Boot, storage, networking, SSH, users and secrets are deliberately not configured until the real host details are available.

## NixOS and dependency management

- The primary nixpkgs pin is `nixos-26.11`.
- `treefmt-nix` is pinned as a tooling input and follows the same nixpkgs pin.
- `flake.lock` is committed. Updating inputs is a deliberate change validated before deployment.
- Build closures on a more capable matching-architecture machine where possible; the Pi should not be a primary build machine.
- NixOS generations provide system rollback, but they are not a backup of application state or media.

## Networking and private remote access

The default posture is private access, not public hosting.

- The existing Cloudflare Zero Trust organisation is reused; a new organisation is not created.
- End-user devices use WARP (Cloudflare One Client) enrolled in that organisation.
- A `cloudflared` connector runs on the homelab host or another host that can reach the homelab LAN, and connects outward to Cloudflare.
- Traffic reaches private resources through Cloudflare private network routes. WARP is the client on-ramp; the tunnel is the server-side connector. Neither alone provides the full path.
- The homelab should normally use a dedicated tunnel in the existing organisation so its routes and credentials have a clear blast radius. An existing tunnel may be reused only if it already runs on the Pi or can correctly reach the homelab network.
- Before adding anything, audit existing tunnels and routes for ownership, reachability and CIDR overlap. Changes to shared WARP device profiles or split tunnels must be additive and tested on one device first.
- WARP enrollment and device revocation are part of the security boundary. Application authentication remains enabled; Cloudflare Access or Gateway policies add controls where applicable but do not replace application auth.

### Addresses and service binding

A private route can use a private IP/CIDR or, where the account and client support it, a private hostname.

- With a CIDR route, the service or a local reverse proxy must listen on an address reachable in that private range. Services bound only to loopback are not reachable through a CIDR destination.
- With hostname routing, an ingress rule can forward a private hostname to a loopback service and avoid exposing the LAN address. Which mode is used depends on the verified Cloudflare features and the chosen network design.
- Direct LAN access should stay local when the client is on site; split tunnels need to avoid unnecessary hairpin traffic.

### Boundary with Cloudflare configuration

Tunnel connectors, local bindings, service configuration, firewall rules and encrypted credentials are managed on the Pi. Cloudflare-side resources (the tunnel object, private routes, WARP split tunnels and enrollment settings) live in Cloudflare's control plane and are not expressed in Nix.

Record Cloudflare-side changes in the repository documentation. Introduce OpenTofu/Terraform or another declarative control-plane layer only if the operational benefit justifies the extra state and secrets.

### Jellyfin and video traffic

Cloudflare's terms restrict serving video and large files through its ordinary proxy/CDN products outside Stream/R2/Enterprise. Private Zero Trust access is a different path from publishing a public hostname, but the treatment of high-volume video remains a grey area. Direct LAN playback is preferred. Before relying on remote Jellyfin streaming, measure throughput and decide whether the private Zero Trust path is acceptable or whether a separate compliant path is required. This is not a bootstrap blocker.

### SSH

SSH is key-only, with no password or root login. It is reachable on the private network or through the private Zero Trust path as decided during host setup; no public SSH port is opened by default.

## Secrets

- sops-nix with age encrypts secret values in the repository.
- Host age private keys and decrypted secret files never enter Git.
- API keys, service credentials and Cloudflare tunnel credentials are injected from files or systemd credentials; they are not placed in the Nix store as plaintext values.
- Losing a host key must be recoverable through an explicit recovery recipient; this is part of the secrets setup task, not assumed.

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
