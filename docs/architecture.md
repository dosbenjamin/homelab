# Architecture

## Purpose

`homelab` is a personal, declarative NixOS infrastructure. The media center is the first workload, not a design constraint for every future service.

## Current state (summary)

- Host: `homelab-pi` (Raspberry Pi 4, 4 GiB, SD boot, USB media disk).
- Production output: `homelab-pi-jellyfin-usb`.
- Access: Cloudflare Zero Trust private access (WARP + Tunnel + Access for Infrastructure). No public exposure.
- Secrets: sops-nix + age, Pi recipient.
- Ops: Restic backups to Cloudflare R2, Homepage health checks, Telegram error notifications, deterministic Telegram media bot.

Detailed status: [../ROADMAP.md](../ROADMAP.md). Procedures: [installation.md](installation.md), [operations.md](operations.md), [recovery.md](recovery.md).

## Principles

- **NixOS + Flakes**: Git is source of truth; `flake.lock` pins dependencies.
- **Small reusable modules**: host facts/identity/secrets stay in host config or secrets.
- **ARM64 first, low-power first**: prefer simple services and direct play.
- **Native services before containers**: containers only with concrete justification.
- **Declarative where possible**: API reconciliation only where upstream has no declarative model.
- **Private by default**: no public ingress, no broad LAN tunnel routes.
- **State is not config**: NixOS generations are not backups.

## Component map

| Area | Current choice | Notes |
| --- | --- | --- |
| Host | `hosts/homelab-pi` | Pi-specific hardware/network/identity; composes base + role modules |
| Base module | `modules/base` | Nix settings/GC/trusted-users; no host identity |
| Secrets | sops-nix + age | Encrypted manifests in `secrets/`; host key outside Git |
| Remote access | Cloudflare Tunnel + WARP | Private web routes on `10.201.0.2`; SSH target `10.201.0.1` |
| Admin SSH | Access for Infrastructure | Short-lived certs; provisioning LAN key only for bootstrap/recovery |
| Media | Nixflix + native Bazarr | Jellyfin/Arr/Seerr/Recyclarr/qBittorrent/Bazarr/FlareSolverr |
| Media data | USB ext4 at `/srv/homelab-media` | App state on SD under `/var/lib/homelab-media` |
| Monitoring | Homepage + custom health check | WARP-only dashboard; systemd timer health JSON |
| Alerts | Telegram | Error-only health alerts + backup failure alert |
| Backups | Restic to Cloudflare R2 | Encrypted offsite state backups; local staged snapshot for consistency |
| Request bot | Deterministic Telegram bot | No AI/model; Seerr remains request source of truth |

## Repository boundaries

```text
hosts/      Host composition and hardware facts
modules/    Reusable NixOS modules
docs/       Architecture, operations, runbooks, ADRs
scripts/    Validation/build/backup helpers
secrets/    Encrypted sops manifests only
tests/      Nix/Python checks
```

Rules:
- No hostnames/IPs/usernames/keys/absolute host paths in reusable modules.
- No plaintext secrets in Nix, Git, or docs.
- No new service/directory without a current purpose.

## Networking and access

- `cloudflared` runs on the Pi and connects outbound to Cloudflare.
- WARP-enrolled clients reach private services through scoped routes.
- Web routes are limited to web UIs/pages needed; no broad LAN CIDR route.
- Jellyfin LAN access is an explicit exception for Chromecast/local playback (`end0` TCP 8096 only).
- Cloudflare control plane (tunnel object/routes/policies/WARP profile) is external to Nix and must be documented when changed.

See [ADR 0004](decisions/0004-private-remote-access.md) and [ADR 0009](decisions/0009-local-jellyfin-and-web-address.md).

## Secrets and identity

- Host age key: `/var/lib/sops-nix/age-key.txt` (not in Git).
- SOPS manifests are encrypted for the Pi recipient.
- Runtime secrets delivered via sops-nix templates/env/credentials.
- Provisioning SSH key is temporary/bootstrap-only; normal SSH uses Access certs.

See [ADR 0003](decisions/0003-secrets-management.md) and [recovery.md](recovery.md).

## Storage and state

- System/config: declarative in Git/Nix.
- App state: `/var/lib/homelab-media`, `/var/lib/recyclarr` (persistent, backed up).
- Media library/downloads: `/srv/homelab-media` on USB (not backed up).
- NixOS rollback handles system closure; restore handles state/media.

See [media-stack.md](media-stack.md) and [observability-and-backups.md](observability-and-backups.md).

## Media design

- Nixflix orchestrates service wiring; Bazarr remains native where appropriate.
- VOSTFR is default request profile; VF and 4K profiles are explicit/manual choices.
- Language/quality is handled by Arr/Recyclarr/Bazarr/Jellyfin config, not by ad-hoc UI state.
- Telegram bot automates Seerr/Prowlarr/Arr/qBittorrent flows deterministically; it does not replace Seerr or become infrastructure admin.

See [ADR 0002](decisions/0002-media-stack-orchestration.md), [ADR 0008](decisions/0008-language-profiles.md), [ADR 0013](decisions/0013-relaxed-french-profiles-and-manual-4k.md), [ADR 0014](decisions/0014-deterministic-telegram-media-bot.md).

## Operations and recovery

- Validate with `./scripts/validate.sh`.
- Deploy deliberately; no destructive actions without approval.
- Backups are encrypted and offsite; restore drill has passed.
- Physical break-glass recovery remains to be drill-tested.

See [operations.md](operations.md), [recovery.md](recovery.md), [runbooks/backup-restore-drill.md](runbooks/backup-restore-drill.md).

## Non-goals / guardrails

- No Kubernetes.
- No public media/admin exposure.
- No AI assistant with model credentials (superseded by deterministic bot).
- No speculative tuning/services without measured need.
