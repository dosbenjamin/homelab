# Installation

Fresh-install procedure for `homelab-pi`. For day-2 changes use [Operations](operations.md); for restore/break-glass use [Recovery](recovery.md).

## What this installs

- Host: Raspberry Pi 4 Model B Rev 1.1 (4 GiB), SD card boot, Ethernet DHCP on `end0`.
- OS: NixOS 26.11 (pinned by `flake.lock`).
- Base posture: declarative config, default-deny firewall, SSH hardening, no plaintext secrets.
- Normal production config: `homelab-pi-jellyfin-usb` (after secrets and host identity are in place).

## Prerequisites

- A Mac/Nix machine with this repo checked out and `nix` available.
- A Linux builder for `aarch64-linux` (required when building the Pi image from macOS).
- SD card reader and a way to write the image.
- Local network access for first boot (router/DHCP visibility).
- The provisioning SSH private key matching the public key in `hosts/homelab-pi/default.nix` (path used below: `~/.ssh/homelab_pi_provisioning`).
- For normal post-install admin, an enrolled Cloudflare WARP client with Access to the Pi target.

## 1. Build the install image

From the repo root:

```sh
./scripts/build-install-image.sh homelab-pi ~/Downloads
```

Notes:
- The script evaluates the pinned flake and builds `config.system.build.images.sd-card` by default.
- It prints the artifact path and SHA-256 checksum. Verify the checksum before flashing.
- For macOS -> aarch64 builds, configure a Linux builder first.
- The image contains public config only. Do not bake age keys, tunnel tokens, API keys, or decrypted secrets into images.

## 2. Flash the SD card

Flash the built image to the SD card using your preferred flashing tool. Verify you selected the correct device.

(Flashing commands are intentionally not scripted here because the target device name is machine-specific and destructive.)

## 3. First boot and LAN provisioning SSH

1. Insert the SD card into the Pi and boot it on Ethernet.
2. Find the Pi's current DHCP lease on the router or local console.
3. Confirm SSH access with the dedicated provisioning key:

```sh
pi_lan_ip='<current Pi LAN IPv4 address>'
ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" true
```

The provisioning image is for bootstrap/recovery only. Normal admin uses Cloudflare Access SSH after cutover.

## 4. Provision the Pi age identity (required before secrets)

Secrets are decrypted on the Pi with a host age identity at `/var/lib/sops-nix/age-key.txt`. Generate or restore it before activating a configuration that expects secrets.

Generate a new identity (fresh host):

```sh
age_keygen="$(command -v age-keygen)"
sudo install -d -o root -g root -m 0700 /var/lib/sops-nix
sudo sh -c 'umask 077; exec "$1" -o /var/lib/sops-nix/age-key.txt' sh "$age_keygen"
sudo "$age_keygen" -y /var/lib/sops-nix/age-key.txt
```

Record the `age1...` recipient and back up the key encrypted with a passphrase stored separately. Full backup/restore commands are in [Recovery](recovery.md#age-identity-backup-and-restore).

## 5. Activate the host configuration

For a fresh install/bootstrap before Access cutover, use the LAN provisioning path:

```sh
NIX_SSHOPTS='-o IdentitiesOnly=yes -i ~/.ssh/homelab_pi_provisioning' \
  nixos-rebuild switch --flake "$PWD#homelab-pi" --target-host "benjamin@$pi_lan_ip" --elevate=sudo --no-reexec
```

If the image is older and does not trust wheel users for remote closure import, use the one-time local bootstrap in [Recovery](recovery.md#bootstrap-when-trusted-users-is-missing).

After Access is working and WARP is connected on your Mac, use the normal remote deploy path from [Operations](operations.md). The production media stack uses:

```sh
nixos-rebuild switch --flake "${HOMELAB_DIR:-$HOME/homelab}#homelab-pi-jellyfin-usb" \
  --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
```

## 6. Verify

Local/LAN checks (bootstrap phase):

```sh
ssh -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" \
  'readlink -f /run/current-system && sudo -n true && systemctl is-failed --quiet || true'
```

Normal checks (after Access cutover, with WARP connected):

```sh
ssh benjamin@10.201.0.1 'readlink -f /run/current-system && systemctl --failed --no-pager'
```

Then follow [Operations](operations.md#post-deploy-checks) for service/endpoint checks.

## Important notes

- Do not expose SSH publicly. The provisioning key is temporary and LAN-only.
- `homelab-pi` is the base/recovery output; `homelab-pi-media` is the SD-only media rollback output; `homelab-pi-jellyfin-usb` is the production output.
- If a switch changes the Cloudflare connector carrying your SSH session, run activation detached (see [Operations](operations.md#remote-rebuild-from-mac)).
- NixOS generations roll back the system closure, not application state/media.
