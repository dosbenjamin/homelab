# Recovery

Use this when secrets, access, state, or the host itself must be recovered. For normal changes use [Operations](operations.md).

## Recovery principles

- Never commit plaintext secrets, keys, or tokens.
- NixOS generations roll back the system closure, not application state/media.
- Prefer the least risky path: rollback -> restore state -> reprovision host.
- Physical recovery is the last resort; the physical drill is still pending (see [ROADMAP](../ROADMAP.md)).

## Age identity backup and restore

The Pi decrypts sops secrets with `/var/lib/sops-nix/age-key.txt` (root-owned, `0700` dir / `0600` file). Keep a passphrase-encrypted backup outside the Pi and store the passphrase separately.

### Create identity (Pi)

```sh
age_keygen="$(command -v age-keygen)"
sudo install -d -o root -g root -m 0700 /var/lib/sops-nix
sudo sh -c 'umask 077; exec "$1" -o /var/lib/sops-nix/age-key.txt' sh "$age_keygen"
sudo "$age_keygen" -y /var/lib/sops-nix/age-key.txt
```

Record the printed `age1...` recipient.

### Back up encrypted copy (Mac)

With WARP/Access working:

```sh
ssh -T benjamin@10.201.0.1 'sudo -n cat /var/lib/sops-nix/age-key.txt' |
  age -p -o "$HOME/homelab-pi.agekey.age"
```

During LAN provisioning bootstrap, use the provisioning key and current DHCP IP instead of `10.201.0.1`.

Verify backup:

```sh
age -d "$HOME/homelab-pi.agekey.age" | age-keygen -y
```

The derived recipient must match the recorded Pi recipient.

### Restore identity on a fresh/reflashed Pi

Before restoring, confirm the backup decrypts to the expected recipient. The remote command refuses to overwrite an existing key.

```sh
(
  set -e
  set -o pipefail
  age -d "$HOME/homelab-pi.agekey.age" |
    ssh -T -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" \
      "benjamin@<current-pi-lan-ip>" \
      "sudo -n sh -c 'set -C; umask 077; install -d -o root -g root -m 0700 /var/lib/sops-nix && cat > /var/lib/sops-nix/age-key.txt'"
)
```

Then verify on the Pi:

```sh
sudo age-keygen -y /var/lib/sops-nix/age-key.txt
```

If the original identity and its backup are both lost, generate a new identity, re-encrypt secrets for the new recipient, and rotate affected credentials.

## Bootstrap when `trusted-users` is missing

Only for older images/systems that reject remote closure import. Run from a local checkout:

```sh
git archive HEAD | ssh -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@<current-pi-lan-ip>" \
  'rm -rf /tmp/homelab-bootstrap && mkdir -p /tmp/homelab-bootstrap && tar -xf - -C /tmp/homelab-bootstrap'
ssh -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@<current-pi-lan-ip>" \
  'sudo nixos-rebuild switch --flake path:/tmp/homelab-bootstrap#homelab-pi'
ssh -o IdentitiesOnly=yes -i "$HOME/.ssh/homelab_pi_provisioning" "benjamin@<current-pi-lan-ip>" \
  'rm -rf /tmp/homelab-bootstrap'
```

Current images already include the required `trusted-users` setting.

## Cloudflared tunnel recovery

The normal host expects the encrypted tunnel token (`secrets/cloudflared-homelab-pi.json`) and renders it via sops-nix. Runtime checks (no token printed):

```sh
ssh benjamin@10.201.0.1 'sudo -n test -s /run/secrets/cloudflared-homelab-pi-token && systemctl is-active cloudflared-homelab-pi.service'
```

If the connector was replaced and SSH disconnected during activation, reconnect with a fresh Access SSH session and verify the active generation/system.

If tunnel credentials are lost/rotated:
1. Recreate/rotate token in Cloudflare control plane (document the change).
2. Update encrypted secret in repo (sops).
3. Deploy with explicit approval.
4. Verify connector health in Cloudflare and local service status.

## Access SSH recovery notes

Normal SSH is Access-only (`10.201.0.1`, user `benjamin`, short-lived certs). The target host key is Cloudflare-managed; confirm target/route/tunnel in Cloudflare dashboard before trusting.

If Access path is unavailable:
- use local console / boot menu to roll back to a known-good generation if possible;
- otherwise reflash provisioning image on a separate SD, boot, restore age identity over LAN, then activate known-good config.

## Application state restore (Restic/R2)

R2 backups cover `/var/lib/homelab-media` and `/var/lib/recyclarr` (not media library/downloads). Restore drill procedure and last verified result are in [backup-restore-drill.md](runbooks/backup-restore-drill.md).

Quick reference (on Pi, as root):

```sh
sudo -n restic-homelab-state snapshots
sudo -n restic-homelab-state restore latest --target /var/backups/homelab-restore
```

Before replacing live state: stop affected services, keep a rollback copy, restore/copy with permissions preserved (`rsync -aHAX --numeric-ids`), restart services, verify.

## Disaster scenarios

### Bad config / broken service
- Roll back generation.
- If state is damaged, restore state from Restic or local backup.

### Lost/corrupt SD card or unbootable Pi
1. Rebuild/flash image (`scripts/build-install-image.sh`).
2. Boot, regain LAN provisioning SSH.
3. Restore age identity.
4. Activate production config.
5. Restore app state from R2 if needed.
6. Reconnect USB media disk (library can be re-acquired if lost).

### Pi replaced
- Reprovision host from flake.
- Restore or recreate age identity (re-encrypt/rotate secrets if recreated).
- Restore Restic password + R2 credentials from password manager / encrypted manifests as appropriate.
- Recreate/verify Cloudflare tunnel/routes/Access target in control plane.

### Lost Restic password or R2 credentials
- Restic password is required to decrypt snapshots: keep it outside the Pi.
- R2 token can be rotated in Cloudflare and updated in `secrets/backup.json`.

## Manual local media-state backup

For ad-hoc local backup (stops media services briefly):

```sh
nix shell --inputs-from . nixpkgs#age -c \
  ./scripts/backup-media-state.sh "$HOME/homelab-media-state.tar.age"
```

See [operations](operations.md) for routine checks and [media stack](media-stack.md) for data layout.
