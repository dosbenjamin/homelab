# AGENTS.md

## Purpose

`homelab` is a personal, declarative, modular and AI-native self-hosted infrastructure. The automated media center is the first use case, not the whole purpose. The intended direction is NixOS with Git as the source of truth, ARM64 first and x86-64 later, low-power operation, native services before containers, and reproducible recovery.

Preserve these intentions:

- The media stack must eventually support per-request VF, VOSTFR, MULTI and VFF/VFQ preferences, quality/resolution choices, subtitle automation and Direct Play on low-power hardware. Only authorized media sources are allowed.
- The later AI media assistant is unprivileged, separate from infrastructure automation, and limited to narrow media tools. It must never receive root access, unrestricted shell access or infrastructure secrets.
- Remote access is private by default through the existing Cloudflare Zero Trust organisation (WARP/Cloudflare One Client with Tunnel private network routes). Cloudflare Tunnel private routes are scoped to web panels and pages, not broad LAN access. Privileged SSH/administration uses Cloudflare Access for Infrastructure, with a documented and tested break-glass path. Do not add public hostnames, inbound ports or Tailscale without an explicit decision recorded in an ADR.

## Before changing anything

- Read `ROADMAP.md`, `README.md`, `docs/architecture.md` and the relevant ADRs.
- Inspect existing code and documentation; preserve unrelated changes.
- Verify upstream documentation and pinned source for NixOS options, package names and API behaviour. Never invent them.
- Explain significant trade-offs and update documentation when behaviour or decisions change.

## Architecture rules

- NixOS and Flakes; dependencies are pinned in `flake.lock` and updated deliberately.
- Host-specific hardware, network, identity and secrets belong in host configuration or secrets, never in reusable modules.
- Keep persistent application state separate from declarative configuration. Do not hardcode host-specific paths in reusable modules.
- Prefer simple, small changes and native services. Justify containers; avoid Kubernetes and speculative abstractions.
- Create directories, modules and services only when they have a current purpose. Do not install services just because they may be useful later.
- Configuration of applications that only offer APIs must be made idempotent where practical.
- Cloudflare control-plane configuration is external to Nix. Document changes to it and keep the boundary explicit.

## Security and operations

- For Pi administration, use the direct Access SSH target from the enrolled WARP client. For LAN provisioning or recovery from the install image, use the Pi's current DHCP address and dedicated SSH key. Follow [installation and recovery](docs/installation-and-recovery.md) for both paths.
- Never commit plaintext secrets. Use sops-nix and age; host private keys and decrypted values stay outside Git.
- Do not deploy, flash, rebuild a remote machine, change Cloudflare, or run destructive commands without explicit approval.
- Do not push to a remote repository without explicit authorization.
- Validate changes before proposing deployment. Report incomplete work and known limitations.
- Do not assume hardware capabilities, storage devices or network layout; collect them from the real host first.

## Validation

Run `./scripts/validate.sh` for formatting, static checks and evaluation checks. Run targeted checks when a full validation is unnecessary. Do not mark work done when validation is missing or failing.

## Roadmap maintenance

`ROADMAP.md` is the resumable source of truth for delivery status. After every task, update:

- the affected milestone's status and checkboxes;
- the "Resume here" section: current task, blockers, next action and last validation;
- new dependencies or decisions, linking to docs or ADRs instead of duplicating them.

Do not mark a milestone done unless its completion criteria are met. Keep the roadmap short; architecture details belong in `docs/`.
