# Installation and recovery

Operational notes for the first `homelab-pi` installation, routine remote
rebuilds and recovery. Architecture and decisions live in
[docs/architecture.md](architecture.md),
[ADR 0006](decisions/0006-install-images-from-flake.md) and
[ROADMAP.md](../ROADMAP.md).

## Current host

- Hardware: Raspberry Pi 4 Model B Rev 1.1, 4 GiB RAM (3.7 GiB visible, no swap).
- Storage: 29.7 GiB SD card; `mmcblk0p1` is a 30 MiB vfat firmware partition and
  `mmcblk0p2` is a 29.7 GiB ext4 root filesystem mounted at `/`. The
  post-trial inventory showed only this SD card, with 22 GiB available on
  the root filesystem. `/var/lib` uses that same filesystem.
- Network: `end0` Ethernet with DHCP. `192.168.0.59` observed during M1 is
  dynamic.
- System: NixOS 26.11 (`26.11.20261223.a70507a`), Linux `6.18.70` aarch64.
- Admin user: `benjamin` in `wheel`, timezone `Europe/Brussels`, locale
  `en_US.UTF-8`.

## Host foundation baseline (M2)

Declared in `hosts/homelab-pi` and evaluated by `./scripts/validate.sh`;
deployed from the Mac to `homelab-pi` as generation 4. Rollback to generation 3
and reactivation of generation 4 succeeded. The operator confirmed the live
checks after final reactivation.

- Firewall: default-deny inbound; TCP 22 is allowed only on the `end0` LAN
  interface for temporary provisioning SSH.
- SSH: public-key authentication only, restricted to `benjamin`; password,
  keyboard-interactive, empty-password, root and X11 logins are disabled;
  `LoginGraceTime` is 30 s and `MaxAuthTries` is 3.
- Admin user: `users.mutableUsers = false`, `benjamin` is in `wheel` and has a
  locked password (`!`). Temporary passwordless sudo remains until M3.
- Storage and tuning: only the 29.7 GiB ext4 SD root exists and there is no
  swap. No extra mounts, swap, zram or sysctl tuning are declared before a
  workload is measured.
- Services: only OpenSSH (temporary provisioning) is enabled in addition to the
  base module's Nix garbage collection; no media or other service is deployed.

## Fresh install from a configured image

Build the host image on the Mac (requires the configured Linux builder):

```sh
./scripts/build-install-image.sh homelab-pi ~/Downloads
```

Verify the printed SHA-256 before writing the image to the SD card. The image
contains public configuration only; the temporary LAN provisioning public key is
in `hosts/homelab-pi/default.nix`, while private keys and secrets are never
embedded (ADR 0006).

After first boot the Pi obtains a DHCP address on `end0`. Look up the current
lease on the router or read the address from the Pi's local console. On the Mac,
set `pi_lan_ip` to that address. SSH provisioning uses the matching private key
at `~/.ssh/homelab_pi_provisioning`, kept outside Git and backed up separately.

```sh
pi_lan_ip='<current Pi LAN IPv4 address>'
ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" true
```

The Mac's nix-darwin configuration provides a `nixos-rebuild` launcher that
uses the homelab flake's locked nixpkgs and accepts `HOMELAB_DIR`
(default `~/homelab`).

## Remote rebuild from the Mac

`nix.settings.trusted-users = [ "@wheel" ]` in `modules/base` lets wheel
administrators import closures with `nix-copy-closure`. Builds run through the
Mac's configured Linux builder. After the Access cutover, connect WARP on
the enrolled Mac and run from the homelab checkout. The production media
configuration is `homelab-pi-media`; `homelab-pi` remains the base provisioning
and recovery output and activating it alone removes the media stack.

```sh
nixos-rebuild switch --flake "${HOMELAB_DIR:-$HOME/homelab}#homelab-pi-media" --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
```

`--elevate=sudo` uses the passwordless wheel sudo configured for the Access administrator. `--no-reexec` prevents the Mac client from evaluating a local `/etc/nixos`
configuration. Without it, remote `switch` and `--rollback` from the Mac
launcher fail.

Inspect generations with:

```sh
ssh benjamin@10.201.0.1 'nixos-rebuild list-generations'
ssh benjamin@10.201.0.1 'ls -l /nix/var/nix/profiles/system-*-link'
```

## M2 activation and rollback from the Mac

This procedure applies before the Access cutover, while LAN provisioning is active.
Run from the root of the Mac checkout containing the M2 changes. Confirm that
the provisioning key works, the SSH connection arrives via `end0`, and
passwordless sudo works. Record the active system and generation before activation.

```sh
ssh -o BatchMode=yes -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" 'ip -brief address show end0; echo "$SSH_CONNECTION"; sudo -n true && readlink -f /run/current-system && nixos-rebuild list-generations'
```

With a way to restart the Pi locally if SSH becomes unavailable, activate the
configuration temporarily. This leaves the previous boot configuration selected.

```sh
NIX_SSHOPTS='-o IdentitiesOnly=yes -i ~/.ssh/homelab_pi_provisioning' \
  nixos-rebuild test --flake "$PWD#homelab-pi" --target-host "benjamin@$pi_lan_ip" --elevate=sudo --no-reexec
```

Open a fresh SSH session, repeat the sudo check and inspect the active
firewall rules to confirm the TCP 22 allowance is restricted to `end0`.
If SSH becomes unavailable during this test, reboot into the previously
selected generation.

Once the checks pass, repeat the command with `switch` in place of `test`.
For the M2 rollback rehearsal, use the same LAN address and key.

```sh
NIX_SSHOPTS='-o IdentitiesOnly=yes -i ~/.ssh/homelab_pi_provisioning' \
  nixos-rebuild switch --rollback --target-host "benjamin@$pi_lan_ip" --elevate=sudo --no-reexec
```

Confirm that the original generation is active and that a fresh LAN SSH session
still has sudo, then reapply M2 with `switch`.
Record the generations and results in the roadmap before closing M2.

## One-time bootstrap for images without `trusted-users`

If a running system does not trust wheel users for remote imports yet,
`nix-copy-closure` from the Mac is rejected. Activate the current configuration
once locally from a repository archive:

```sh
git archive HEAD | ssh -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" 'rm -rf /tmp/homelab-bootstrap && mkdir -p /tmp/homelab-bootstrap && tar -xf - -C /tmp/homelab-bootstrap'
ssh -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" 'sudo nixos-rebuild switch --flake path:/tmp/homelab-bootstrap#homelab-pi'
ssh -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" 'rm -rf /tmp/homelab-bootstrap'
```

Images built from the current flake already include `trusted-users`, so this
step is only needed for older systems. It requires the Pi to fetch its pinned
flake inputs.

## Rollback

After the Access cutover, connect WARP on the Mac and switch to the previous
generation through Access. If that generation predates Access SSH, arrange
local access before rolling back.

```sh
nixos-rebuild switch --rollback --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
```

or locally on the Pi:

```sh
sudo nixos-rebuild switch --rollback
```

When a switch changes the Cloudflare connector that carries the active SSH
session, run the activation from a detached transient systemd unit (for
example with `systemd-run --no-block`) so session loss cannot interrupt it,
then reconnect and verify. Verify with `nixos-rebuild list-generations` and
open a fresh SSH session using the access path configured in the selected
generation. NixOS generations roll back the system closure only, not
application state or media.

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
- The media stack keeps persistent state under `/var/lib/homelab-media` and
  `/var/lib/recyclarr`; the manual encrypted state backup procedure is in
  [media stack configuration](media-stack.md#backup-and-operational-procedures)
  and the automated R2/Restic backup, restore and disaster-recovery steps are
  in [observability and backups](observability-and-backups.md). The R2
  restore drill and reboot check completed on 2026-12-27; see the
  [verification results](observability-and-backups.md#verification-results-2026-12-27).

## Verified on homelab-pi (2026-12-25)

- Generation 1: first flashed image.
- Generation 2: one-time local bootstrap adding `trusted-users = root @wheel`.
- Generation 3: remote rebuild from the Mac with a temporary
  `/etc/homelab/m1-rebuild-test` marker containing `ok`.
- Rollback from generation 3 to generation 2 via the Mac succeeded.

## Age identities and recovery

The Pi uses a dedicated age identity at `/var/lib/sops-nix/age-key.txt`.
The directory is root-owned with mode `0700` and the key has mode `0600`.
Provision it after boot. sops-nix uses this file and does not import the
machine's SSH host keys. The Pi's public recipient is the only SOPS recipient
for its secrets. Recovery uses the passphrase-encrypted copy of the Pi identity
and its separately stored passphrase. See
[ADR 0003](decisions/0003-secrets-management.md).

Use `nix shell --inputs-from . nixpkgs#age` from a checkout of this repository
to obtain the pinned `age` tools. Run the following in a Pi shell with
`age-keygen` available. Resolve its path before invoking sudo so the command
works when age is provided by a Nix shell.

```sh
age_keygen="$(command -v age-keygen)"
sudo install -d -o root -g root -m 0700 /var/lib/sops-nix
sudo sh -c 'umask 077; exec "$1" -o /var/lib/sops-nix/age-key.txt' sh "$age_keygen"
sudo "$age_keygen" -y /var/lib/sops-nix/age-key.txt
```

If the key already exists, read its public recipient with the last command.
`age-keygen -o` refuses to overwrite an existing identity. Record the
`age1…` recipient for the future `.sops.yaml` creation rule.

On the Mac, pipe the key into `age -p` and store the passphrase separately.
Use the Access target below once enrolled and connected to WARP. During initial
LAN provisioning, use `"benjamin@$pi_lan_ip"` with the explicit key options
from the first-boot SSH check.

```sh
ssh -T benjamin@10.201.0.1 'sudo -n cat /var/lib/sops-nix/age-key.txt' |
  age -p -o "$HOME/homelab-pi.agekey.age"
```

Store the encrypted file in the chosen backup location. Set `backup_file` to
the stored copy and verify that the resulting recipient matches the Pi.

```sh
age -d "$backup_file" |
  age-keygen -y
```

After a reinstall, set `pi_lan_ip` to the current DHCP address and restore
the verified backup over the trusted LAN provisioning path before activating a generation with declared secrets. Confirm
that the backup decrypts to the recorded public recipient first. The remote
shell refuses to overwrite an existing identity. Run from the Mac in a
`bash` or `zsh` shell with the pinned age tools available.

```sh
(
  set -e
  set -o pipefail
  age -d "$backup_file" |
    ssh -T -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@$pi_lan_ip" "sudo -n sh -c 'set -C; umask 077; install -d -o root -g root -m 0700 /var/lib/sops-nix && cat > /var/lib/sops-nix/age-key.txt'"
)
```

Re-derive the recipient on the Pi and compare it with the recorded value
before activation. If the transfer fails, inspect the destination for a partial
file before retrying. Verify that activation installs the declared secrets
without printing their values.

If the original identity and access to the backup are both lost, generate a
new identity and reissue the affected credentials before encrypting them for
the new recipient. If the old private identity may have been exposed, rotate
the affected credentials and encrypt the replacements using a new SOPS data
key and the new recipient.

## Verify the Homelab Pi tunnel connector

The SD-card image uses LAN provisioning. The normal host generation installs
the encrypted `Homelab Pi` token through sops-nix and passes it to
`cloudflared-homelab-pi.service` via a systemd credential. Restore the Pi identity
before activating that generation on a fresh install.

After a temporary activation from the Mac, check the service and its runtime
secret over Access SSH from the enrolled Mac without printing the token:

```sh
ssh benjamin@10.201.0.1 'sudo -n test -s /run/secrets/cloudflared-homelab-pi-token && systemctl is-active cloudflared-homelab-pi.service'
```

Confirm that the tunnel shows a healthy connector in the Cloudflare dashboard.
After activation, verify a fresh Access SSH session and Jellyfin over WARP.
Confirm that the shared connector is the only active `cloudflared-*.service`. See
[ADR 0004](decisions/0004-private-remote-access.md).

If activation restarts the shared connector, the SSH session running
`nixos-rebuild` can disconnect while activation continues on the Pi. In the
consolidation test, a fresh Access session confirmed the requested active
generation and the unchanged boot profile after the connector returned.

## Verify SSH through Access for Infrastructure

Connect from an enrolled client directly to the IP target:

```sh
ssh benjamin@10.201.0.1
```

Cloudflare terminates the client SSH session and presents its own host key.
Confirm the expected target, route and tunnel in the Cloudflare dashboard
before trusting the proxy key on first connection. If the IP was previously
recorded with the direct Pi key, verify the proxy key before replacing the
entry for the target IP. The LAN host key has a separate entry.
Verify the decision in **Access authentication logs** using the
**Infrastructure** application type. The Pi SSH journal should record
certificate authentication.

## Deploy after the Access cutover

With WARP connected, test a new generation through Access:

```sh
nixos-rebuild test --flake "$PWD#homelab-pi" --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
ssh benjamin@10.201.0.1 'sudo -n id -u'
```

Verify the active listener on the Pi and check that a new connection to port
22 at its LAN address fails. Confirm the Infrastructure Access event in
Cloudflare before making the generation persistent through the same Access
target. The `test` activation keeps the previous boot generation selected.

## Physical SSH recovery

The normal system's SSH listener requires Cloudflare Access. For physical
recovery, select a previously verified bootable generation from the local boot
menu if it offers a usable access path. Otherwise, use a separate SD card with
the configured provisioning image, boot it on the Pi and restore the age key
over LAN before activating the normal host configuration. Retain the original
card for data recovery. The SD-card image has temporary LAN provisioning
access. Local boot rollback and fresh-install restoration still need a live
recovery drill.
