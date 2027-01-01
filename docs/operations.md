# Operations

Day-2 procedures for the running Pi. For first install see [Installation](installation.md). For restores/break-glass see [Recovery](recovery.md).

## Safety rules

- Do not deploy, flash, rebuild remote hosts, change Cloudflare, or run destructive commands without explicit approval.
- Do not commit/push secrets or plaintext credentials.
- Prefer validation before deployment; report incomplete/failed validation.
- Keep Cloudflare control-plane changes documented (they are external to Nix).

## Access paths

| Purpose | Path |
| --- | --- |
| Normal admin SSH | `ssh benjamin@10.201.0.1` (WARP + Access for Infrastructure) |
| LAN provisioning/bootstrap SSH | `ssh -i ~/.ssh/homelab_pi_provisioning benjamin@<current-dhcp-ip>` |
| Homepage (WARP) | `http://10.201.0.2:3000` |
| Jellyfin (WARP) | `http://10.201.0.2:8096` |
| Jellyfin (LAN, Chromecast/local) | `http://192.168.0.59:8096` |
| Seerr (WARP) | `http://10.201.0.2:5055` |

## Validate before deploy

```sh
./scripts/validate.sh
```

Targeted checks are fine when full validation is unnecessary, but do not claim full validation passed.

## Remote rebuild from Mac

Prereqs: WARP connected, Access SSH works, repo checked out on Mac.

```sh
nixos-rebuild switch --flake "${HOMELAB_DIR:-$HOME/homelab}#homelab-pi-jellyfin-usb" \
  --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
```

Notes:
- `--elevate=sudo` uses passwordless sudo for the Access admin path.
- `--no-reexec` avoids local `/etc/nixos` evaluation surprises on macOS.
- Use `#homelab-pi-media` for SD-only rollback config, `#homelab-pi` for base/recovery config.
- If the activation may restart the Cloudflare connector carrying the current SSH session, run it detached (e.g. transient systemd unit) and verify from a fresh SSH session.

## Rollback

Remote (preferred when Access is healthy):

```sh
nixos-rebuild switch --rollback --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
```

Local on the Pi:

```sh
sudo nixos-rebuild switch --rollback
```

Then confirm:

```sh
ssh benjamin@10.201.0.1 'nixos-rebuild list-generations | tail -n 20'
ssh benjamin@10.201.0.1 'readlink -f /run/current-system && readlink -f /run/booted-system'
```

Generations roll back the system closure only; application state/media are not rolled back.

## Post-deploy checks

```sh
ssh benjamin@10.201.0.1 'systemctl --failed --no-pager'
ssh benjamin@10.201.0.1 'sudo -n cat /run/homelab-health/status.json'
```

Expected quick signals:
- no failed units (or investigate immediately);
- health status is `ok`/warning-only as understood;
- WARP endpoints respond (`:3000`, `:8096`, `:5055`);
- LAN Jellyfin responds if local casting is needed.

## Media bot operations

The Telegram media bot is deterministic (no LLM). Commands are handled only for the configured chat ID.

Common diagnostics:

```sh
ssh benjamin@10.201.0.1 'sudo -n systemctl status homelab-media-bot.service --no-pager'
ssh benjamin@10.201.0.1 'sudo -n journalctl -u homelab-media-bot.service -n 100 --no-pager'
ssh benjamin@10.201.0.1 'sudo -n homelab-media-bot --once "/status Frozen 2"'
```

Safe dry-run style check (read-only mode):

```sh
ssh benjamin@10.201.0.1 'sudo -n env MEDIA_BOT_READ_ONLY=1 homelab-media-bot --once "/cancel Le Daim"'
```

## Backup / health operations

```sh
ssh benjamin@10.201.0.1 'sudo -n systemctl status homelab-health.timer restic-backups-homelab-state.timer --no-pager'
ssh benjamin@10.201.0.1 'sudo -n restic-homelab-state snapshots | tail -n 20'
```

For restore procedure and drills, use [Recovery](recovery.md) and [Backup/restore drill runbook](runbooks/backup-restore-drill.md).

## Cloudflare control-plane notes

Nix manages local connector/config on the Pi. Cloudflare-side tunnel/routes/WARP/profile settings are external control-plane state.

When changing Cloudflare-side settings:
- keep changes narrow and documented;
- prefer private routes/targets only;
- do not add public hostnames/inbound ports or broad LAN routes;
- record the change in docs/roadmap/ADR as appropriate.
