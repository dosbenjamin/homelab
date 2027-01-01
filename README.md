# homelab

Personal, declarative, modular self-hosted infrastructure built on NixOS.

The first real use case is an automated media center (Jellyfin + *arr stack + Seerr + Bazarr + qBittorrent), but the repository is structured as a general homelab foundation, not a one-off media server.

## Current state

- **Host:** `homelab-pi` (Raspberry Pi 4, 4 GiB) running NixOS 26.11 from SD, Ethernet DHCP (`end0`).
- **Production config:** `.#nixosConfigurations.homelab-pi-jellyfin-usb` (USB media disk mounted at `/srv/homelab-media`; app state on SD).
- **Access:** private only via Cloudflare Zero Trust (WARP + Tunnel). No public hostnames, no inbound ports.
- **Admin SSH:** `ssh benjamin@10.201.0.1` (Access for Infrastructure, WARP required).
- **Web (WARP):** Homepage `http://10.201.0.2:3000`, Jellyfin `http://10.201.0.2:8096`, Seerr `http://10.201.0.2:5055`.
- **LAN:** Jellyfin only at `http://192.168.0.59:8096` (Chromecast/local playback; DHCP reservation recommended).
- **Status:** media stack, monitoring, encrypted R2 backups, restore drill, and deterministic Telegram bot are implemented. Physical recovery drill remains pending.

Details and evidence: [ROADMAP](ROADMAP.md), [docs index](docs/index.md).

## Installation (fresh Pi)

### Prerequisites

- Nix installed on your admin machine (macOS supported).
- This repository checked out locally.
- A Linux builder for `aarch64-linux` when building from macOS.
- SD card + flasher, Ethernet on the Pi, router/DHCP access for first boot.
- Provisioning SSH private key matching `hosts/homelab-pi/default.nix` (`~/.ssh/homelab_pi_provisioning` in examples).

### 1. Build the SD image

```sh
./scripts/build-install-image.sh homelab-pi ~/Downloads
```

The script builds the pinned flake image and prints a SHA-256 checksum. Verify the checksum before flashing.

### 2. Flash and boot

Flash the generated image to the SD card (use a device-specific command/tool; this is destructive). Boot the Pi on Ethernet and find its current DHCP lease (`<pi-lan-ip>`).

### 3. Bootstrap SSH (LAN, temporary)

```sh
pi_lan_ip='<current-pi-lan-ip>'
ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" \
  "benjamin@$pi_lan_ip" true
```

### 4. Provision host age identity

The Pi needs `/var/lib/sops-nix/age-key.txt` before activating a config that decrypts secrets. Generate/restore it, record the `age1...` recipient, and store an encrypted backup outside the Pi.

See: [Recovery: age identity backup and restore](docs/recovery.md#age-identity-backup-and-restore).

### 5. Activate configuration

Bootstrap/base activation over LAN:

```sh
NIX_SSHOPTS='-o IdentitiesOnly=yes -i ~/.ssh/homelab_pi_provisioning' \
  nixos-rebuild switch --flake "$PWD#homelab-pi" \
  --target-host "benjamin@$pi_lan_ip" --elevate=sudo --no-reexec
```

Production media activation (after Access/WARP is working and secrets are in place):

```sh
nixos-rebuild switch --flake "${HOMELAB_DIR:-$HOME/homelab}#homelab-pi-jellyfin-usb" \
  --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
```

Full procedure and caveats: [docs/installation.md](docs/installation.md).

## Common operations

```sh
./scripts/validate.sh                    # format/check/eval/tests
ssh benjamin@10.201.0.1 'systemctl --failed --no-pager'
ssh benjamin@10.201.0.1 'sudo -n cat /run/homelab-health/status.json'
```

- Rebuild/rollback: [docs/operations.md](docs/operations.md)
- Recovery/restore/break-glass: [docs/recovery.md](docs/recovery.md)
- Media stack details: [docs/media-stack.md](docs/media-stack.md)
- Monitoring/backups: [docs/observability-and-backups.md](docs/observability-and-backups.md)

## Repository layout

```text
.
├── docs/       Architecture, operations, runbooks, ADRs
├── hosts/      Host-specific NixOS configurations
├── modules/    Reusable NixOS modules
├── scripts/    Validation/build/backup helpers
├── secrets/    Encrypted SOPS manifests (no plaintext secrets)
└── tests/      Nix checks and Python tests
```

## Security model (summary)

- Secrets are encrypted with **sops-nix + age**; decrypted only on target hosts.
- Remote access is private by default (Cloudflare WARP/Tunnel).
- SSH admin uses Access for Infrastructure; provisioning SSH is temporary/LAN-only.
- No public exposure, no broad LAN tunnel routes, no plaintext secrets in Git.

See [Architecture](docs/architecture.md) and [ADR index](docs/decisions/README.md).

## Documentation

- [Docs index](docs/index.md)
- [Installation](docs/installation.md)
- [Operations](docs/operations.md)
- [Recovery](docs/recovery.md)
- [Architecture](docs/architecture.md)
- [Media stack](docs/media-stack.md)
- [Observability & backups](docs/observability-and-backups.md)
- [Decisions (ADRs)](docs/decisions/README.md)
- [Roadmap](ROADMAP.md)
- [Agent instructions](AGENTS.md)
