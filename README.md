# homelab

Personal, declarative, modular self-hosted infrastructure, built on NixOS.

The first use case is an automated media center (Jellyfin, the Arr applications, requests, subtitles and quality automation). The media center is one feature of the homelab, not its entire purpose.

## Status

The Raspberry Pi 4 runs NixOS from a 29.7 GiB SD card with Ethernet DHCP on
`end0`. Remote rebuilds and generation rollback have been verified. Routine
administration uses Cloudflare Access for Infrastructure from an enrolled
WARP client. The provisioning image uses direct SSH to the Pi's current LAN
address with a dedicated key. See the [installation and recovery procedure](docs/installation-and-recovery.md).

The Pi's encrypted tunnel credential is managed with sops-nix. The
`Homelab Pi` tunnel carries the SSH infrastructure target and the Jellyfin
pilot route. Jellyfin playback was verified over WARP. The validated media
stack is active in [`homelab-pi-media`](docs/media-stack.md): Jellyfin,
Radarr, Sonarr, Prowlarr, Seerr, Recyclarr, qBittorrent and native Bazarr
are configured from Git with encrypted credentials and an authorized source.
M6 observability is active on the production output: the WARP-only Homepage
dashboard is at `http://10.201.0.2:3000`, health checks run every minute,
encrypted Restic backups go to Cloudflare R2, and Telegram error alerts and
backup-failure notifications are active. The restore drill and
simulated-failure detection were verified on 2026-12-27; see
[observability and backups](docs/observability-and-backups.md) and the
[roadmap](ROADMAP.md).

## Direction

- NixOS and Nix Flakes, with Git as the source of truth and dependencies pinned in `flake.lock`.
- Reusable modules separate from host-specific hardware, network and identity configuration.
- ARM64 Raspberry Pi first, with x86-64 and Proxmox support possible later.
- Native NixOS services first; containers only when they provide a concrete benefit.
- Declarative application configuration and idempotent API reconciliation where upstream supports it.
- Secrets encrypted with sops-nix and age, never stored in plaintext.
- Private remote access through the existing Cloudflare Zero Trust organisation, using WARP/Cloudflare One Client and Tunnel private network routes limited to web panels and pages; privileged SSH access uses Cloudflare Access for Infrastructure. Public exposure is not the default.
- Low-power operation and evidence-based tuning rather than speculative optimisation.

Detailed decisions and constraints are in [docs/architecture.md](docs/architecture.md) and [docs/decisions](docs/decisions).

## Repository layout

Only directories with current content are present.

```text
.
├── docs/       Architecture and architecture decision records
├── hosts/      Host-specific NixOS configurations
├── modules/    Reusable NixOS modules
├── scripts/    Development and operational utilities
├── secrets/    Encrypted SOPS manifests
└── tests/      Validation fixtures
```

Custom packages will be added under `packages/` when needed.

## Validation

```sh
./scripts/validate.sh
```

The script enables the required Nix experimental features for its own invocation. To format the flake and Nix files:

```sh
nix --extra-experimental-features 'nix-command flakes' fmt
```

If the flake files are not yet tracked by Git, pass the working tree explicitly as `path:/absolute/path/to/homelab`.

## Fresh-install image

Build a configured SD-card image for a host in `nixosConfigurations` from the flake (initial host: `homelab-pi`):

```sh
./scripts/build-install-image.sh <host> [output-dir]
```

The script evaluates the pinned NixOS inputs (fetching them automatically if missing), builds the `sd-card` image variant and copies the artifact to the output directory (current directory by default), printing its SHA-256 checksum. Override the variant with `NIXOS_IMAGE_VARIANT`.

Install images contain public declarative configuration only. Never bake host private keys, Cloudflare tunnel credentials, API tokens or decrypted secrets into an image. See [ADR 0006](docs/decisions/0006-install-images-from-flake.md).

Building an `aarch64-linux` image on macOS requires a configured Linux builder (local VM or remote SSH builder).

## Documentation

- [Architecture](docs/architecture.md)
- [Media stack configuration](docs/media-stack.md)
- [Observability and backups](docs/observability-and-backups.md)
- [Lightweight observability and encrypted R2 backups](docs/decisions/0011-observability-and-backups.md)
- [Telegram error notifications](docs/decisions/0012-telegram-error-notifications.md)
- [Relaxed French profiles and manual 4K profiles](docs/decisions/0013-relaxed-french-profiles-and-manual-4k.md)
- [Deterministic Telegram media request bot](docs/decisions/0014-deterministic-telegram-media-bot.md)
- [Language profiles for VOSTFR and VF requests](docs/decisions/0008-language-profiles.md)
- [Local Jellyfin access and consolidated web address](docs/decisions/0009-local-jellyfin-and-web-address.md)
- [Installation and recovery](docs/installation-and-recovery.md)
- [Architecture decision records](docs/decisions)
- [Roadmap](ROADMAP.md)
- [Agent instructions](AGENTS.md)

## Secrets

Never commit plaintext credentials, private keys or tokens. The Pi configuration uses sops-nix and `secrets/cloudflared-homelab-pi.json` for the shared tunnel, `secrets/jellyfin.json` for Jellyfin and `secrets/media-stack.json` for the permanent media services. See the [age identity and recovery procedure](docs/installation-and-recovery.md#age-identities-and-recovery).
