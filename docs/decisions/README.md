# Architecture Decision Records

ADRs capture durable decisions. They explain *why* the system is shaped this way. For current procedures, use the docs in `../`.

## Index

| ID | Status | Date | Summary |
| --- | --- | --- | --- |
| [0001](0001-nixos-flakes-and-pinned-dependencies.md) | Accepted | 2026-12-25 | Use NixOS flakes with pinned dependencies and Git as source of truth. |
| [0002](0002-media-stack-orchestration.md) | Accepted | 2026-12-25 | Use Nixflix on native NixOS modules; keep Bazarr native; do not mix Nixarr. |
| [0003](0003-secrets-management.md) | Accepted | 2026-12-25 | Use sops-nix + age; host key outside Git; runtime secret delivery only. |
| [0004](0004-private-remote-access.md) | Accepted | 2026-12-25 | Private access via existing Cloudflare Zero Trust; WARP + Tunnel; no public exposure. |
| [0005](0005-ai-media-assistant-boundary.md) | Superseded by 0014 | 2026-12-25 | Original boundary for a possible AI media assistant (not implemented). |
| [0006](0006-install-images-from-flake.md) | Accepted | 2026-12-25 | Build fresh-install images from the flake; no secrets baked in. |
| [0007](0007-jellyfin-abyss-theme.md) | Accepted | 2026-12-26 | Declarative Jellyfin Abyss theme packaging/reconciliation. |
| [0008](0008-language-profiles.md) | Accepted | 2026-12-26 | VOSTFR default / VF manual profile model via TRaSH/Recyclarr/Seerr. |
| [0009](0009-local-jellyfin-and-web-address.md) | Accepted | 2026-12-27 | Consolidate WARP web address; keep Jellyfin LAN-only exception for casting. |
| [0010](0010-no-ai-media-assistant.md) | Superseded by 0014 | 2026-12-27 | Do not build AI media assistant (Seerr covered original need). |
| [0011](0011-observability-and-backups.md) | Accepted | 2026-12-27 | Lightweight Homepage/health checks + encrypted Restic backups to R2. |
| [0012](0012-telegram-error-notifications.md) | Accepted | 2026-12-27 | Telegram error/backup-failure notifications (error-only state changes). |
| [0013](0013-relaxed-french-profiles-and-manual-4k.md) | Accepted | 2026-12-27 | Relax 1080p French profiles; add manual 4K profiles; keep VOSTFR default. |
| [0014](0014-deterministic-telegram-media-bot.md) | Accepted | 2026-12-27 | Deterministic Telegram media bot (no AI) with Seerr as request source of truth. |

## Rules

- Never delete ADRs; supersede them.
- Update status links on both sides when superseding.
- Keep ADRs concise: context, decision, consequences, references.
- Operational detail belongs in docs/runbooks; ADRs record decisions.
