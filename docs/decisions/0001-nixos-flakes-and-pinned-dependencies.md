# 0001: Use NixOS Flakes with pinned dependencies

- Status: Accepted
- Date: 2026-12-25

## Context

The homelab must be reproducible, declarative and reviewable, and must eventually support more than one machine architecture. At bootstrap, the environment provided Nix and the target host had yet to be installed.

## Decision

Use NixOS with Nix Flakes and Git as the source of truth.

- Pin nixpkgs to the stable `nixos-26.11` branch in `flake.nix`; `flake.lock` commits the exact revision.
- Pin tooling inputs separately; `treefmt-nix` follows the primary nixpkgs input.
- Update inputs deliberately and validate before deployment.
- Keep reusable modules in `modules/` and host-specific composition in `hosts/` once real hosts exist.
- Do not expose a `nixosConfigurations` host until there is real hardware and identity information.

The initial repository declared tooling and a base module. The Pi host configuration was added after hardware inventory in M1.

## Consequences

- Builds are reproducible from the lockfile and reviewable through Git history.
- The system can be evaluated on aarch64 while the Raspberry Pi is unavailable.
- Flake commands require Flakes to be enabled; the validation script passes the experimental feature flags explicitly.
- NixOS 26.11 is the baseline. If a later media-stack input requires unstable nixpkgs, it must be isolated and recorded in a new decision rather than silently changing the host baseline.
- NixOS generations support system rollback, not application-data backup.
