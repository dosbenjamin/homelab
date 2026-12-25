# Installation and recovery

Operational notes for the first `homelab-pi` installation, routine remote
rebuilds and recovery. Architecture and decisions live in
[docs/architecture.md](architecture.md),
[ADR 0006](decisions/0006-install-images-from-flake.md) and
[ROADMAP.md](../ROADMAP.md).

## Current host

- Hardware: Raspberry Pi 4 Model B Rev 1.1, 4 GiB RAM (3.7 GiB visible, no swap).
- Storage: 29.7 GiB SD card; `mmcblk0p1` is a 30 MiB vfat firmware partition and
  `mmcblk0p2` is a 29.7 GiB ext4 root filesystem mounted at `/`.
- Network: `end0` Ethernet with DHCP. `192.168.0.59` observed during M1 is
  dynamic.
- System: NixOS 26.11 (`26.11.20261223.a70507a`), Linux `6.18.70` aarch64.
- Admin user: `benjamin` in `wheel`, timezone `Europe/Brussels`, locale
  `en_US.UTF-8`.

## Fresh install from a configured image

Build the host image on the Mac (requires the configured Linux builder):

```sh
./scripts/build-install-image.sh homelab-pi ~/Downloads
```

Verify the printed SHA-256 before writing the image to the SD card. The image
contains public configuration only; the temporary LAN provisioning public key is
in `hosts/homelab-pi/default.nix`, while private keys and secrets are never
embedded (ADR 0006).

After first boot the Pi obtains a DHCP address on `end0`. SSH provisioning uses
the matching private key on the Mac, kept outside Git at
`~/.ssh/homelab_pi_provisioning` and backed up separately. The Mac's separate
nix-darwin repository provides the declarative `~/.ssh/config` alias:

```sshconfig
Host homelab-pi
  HostName 192.168.0.59
  User benjamin
  IdentityFile ~/.ssh/homelab_pi_provisioning
  IdentitiesOnly yes
```

It also provides a `nixos-rebuild` launcher that uses the homelab flake's locked
nixpkgs and accepts `HOMELAB_DIR` (default `~/homelab`). If the DHCP address
changes, update the alias (or configure a DHCP reservation). Check access with:

```sh
ssh -o BatchMode=yes homelab-pi true
```

## Remote rebuild from the Mac

`nix.settings.trusted-users = [ "@wheel" ]` in `modules/base` lets wheel
administrators import closures with `nix-copy-closure`. Builds run through the
Mac's configured Linux builder. From the homelab checkout:

```sh
nixos-rebuild switch --flake "${HOMELAB_DIR:-$HOME/homelab}#homelab-pi" --target-host homelab-pi --elevate=sudo --no-reexec
```

`--elevate=sudo` uses the temporary passwordless wheel sudo from M1 (revisit in
M3). `--no-reexec` prevents the Mac client from evaluating a local `/etc/nixos`
configuration. Without it, remote `switch` and `--rollback` from the Mac
launcher fail.

Inspect generations with:

```sh
ssh homelab-pi 'nixos-rebuild list-generations'
ssh homelab-pi 'ls -l /nix/var/nix/profiles/system-*-link'
```

## One-time bootstrap for images without `trusted-users`

If a running system does not trust wheel users for remote imports yet,
`nix-copy-closure` from the Mac is rejected. Activate the current configuration
once locally from a repository archive:

```sh
git archive HEAD | ssh homelab-pi 'rm -rf /tmp/homelab-bootstrap && mkdir -p /tmp/homelab-bootstrap && tar -xf - -C /tmp/homelab-bootstrap'
ssh homelab-pi 'sudo nixos-rebuild switch --flake path:/tmp/homelab-bootstrap#homelab-pi'
ssh homelab-pi 'rm -rf /tmp/homelab-bootstrap'
```

Images built from the current flake already include `trusted-users`, so this
step is only needed for older systems. It requires the Pi to fetch its pinned
flake inputs.

## Rollback

Switch the running system to the previous generation from the Mac:

```sh
nixos-rebuild switch --rollback --target-host homelab-pi --elevate=sudo --no-reexec
```

or locally on the Pi:

```sh
sudo nixos-rebuild switch --rollback
```

Verify with `nixos-rebuild list-generations`; SSH remains reachable. NixOS
generations roll back the system closure only, not application state or media.

## Recovery

- If the Pi is unreachable or a configuration prevents boot or SSH access,
  rebuild and reflash a fresh image from the current flake with
  `scripts/build-install-image.sh` (verify SHA-256) and restore data
  separately.
- A lost provisioning private key cannot be recovered cryptographically.
  Rotate the public key in the host configuration, rebuild and reflash the
  image (or use local console access until M3 provides a tested break-glass
  path).
- Boot-time selection of older extlinux generations was not verified in M1;
  runtime generation rollback was. Do not rely on a boot-menu fallback until it
  has been tested.
- No application state exists yet; backup and restore drills are defined with
  services in later milestones.

## Verified on homelab-pi (2026-12-25)

- Generation 1: first flashed image.
- Generation 2: one-time local bootstrap adding `trusted-users = root @wheel`.
- Generation 3: remote rebuild from the Mac with a temporary
  `/etc/homelab/m1-rebuild-test` marker containing `ok`.
- Rollback from generation 3 to generation 2 via the Mac succeeded.
