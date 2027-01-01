# Documentation index

This repository is a long-lived personal homelab. The docs are split by intent so you can return years later and understand what exists, why it exists, and how to use it.

## Read this first

- [README](../README.md) - project purpose, current state, and installation.
- [Architecture](architecture.md) - stable design, boundaries, and component map.
- [ROADMAP](../ROADMAP.md) - current status, blockers, next action, last validation.
- [Decision records](decisions/README.md) - durable "why" behind major choices.

## By task

| I want to... | Read |
| --- | --- |
| Understand the system and its constraints | [Architecture](architecture.md), [ADR index](decisions/README.md) |
| Install or reinstall the Pi from scratch | [Installation](installation.md) |
| Operate the running system (rebuild, rollback, checks, bot) | [Operations](operations.md) |
| Recover secrets, state, or a broken host | [Recovery](recovery.md) |
| Understand the media stack and its limits | [Media stack](media-stack.md), [Media verification runbook](runbooks/media-verification.md) |
| Understand monitoring, alerts, and backups | [Observability and backups](observability-and-backups.md), [Backup/restore drill runbook](runbooks/backup-restore-drill.md) |
| Know what agents must preserve | [AGENTS](../AGENTS.md) |

## Source of truth

- **Desired state / code:** Nix flake, modules, host config, scripts.
- **Current delivery status:** [ROADMAP](../ROADMAP.md).
- **Durable decisions:** [docs/decisions/](decisions/README.md).
- **Operational procedures:** installation/operations/recovery docs.
- **Historical evidence:** runbooks (dated verification and drills).

## Current production facts (2026-12-28)

- Host: Raspberry Pi 4 (`homelab-pi`), NixOS 26.11, SD boot, USB media disk mounted at `/srv/homelab-media`.
- Production config: `.#nixosConfigurations.homelab-pi-jellyfin-usb` (SD-only `homelab-pi-media` kept as rollback; `homelab-pi` is base/recovery).
- Private access: Cloudflare Zero Trust / WARP only. No public hostnames or inbound ports.
- Admin SSH: `ssh benjamin@10.201.0.1` from an enrolled WARP client (Access for Infrastructure).
- Web endpoints over WARP: Homepage `http://10.201.0.2:3000`, Jellyfin `http://10.201.0.2:8096`, Seerr `http://10.201.0.2:5055`.
- LAN: Jellyfin only on `http://192.168.0.59:8096` (DHCP reservation recommended).
- Secrets: sops-nix + age; no plaintext secrets in Git/Nix store.
- Backups: encrypted Restic snapshots to Cloudflare R2; restore drill passed on 2026-12-27.
