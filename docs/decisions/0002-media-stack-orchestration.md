# 0002: Media stack orchestration

- Status: Proposed
- Date: 2026-12-25

## Context

The first use case is a declaratively configured media center: Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, Bazarr, Recyclarr and a download client. Service installation is only part of the requirement; interconnections, library configuration, quality profiles, custom formats, storage permissions and credentials should also be reproducible.

The main options considered were native NixOS modules, Nixarr and Nixflix.

- Native modules are stable and predictable, but most cross-service configuration is imperative UI work unless a repository-owned API layer is written.
- Nixarr has broad service coverage, including Bazarr, Recyclarr and Transmission/qBittorrent. Its declarative sync covers Prowlarr connections, Arr download clients and Bazarr connections, but Jellyfin library and Seerr configuration coverage is narrower. Upstream warns that its interface is not yet stable.
- Nixflix orchestrates services through their APIs and covers Jellyfin libraries/users, Seerr integration, Arr connections, download clients, Recyclarr/TRaSH and reverse proxy/VPN options. Its flake declares `aarch64-linux`, but the project moves quickly, and there is no Bazarr module in the current source tree.

Seerr does not currently provide a reliable per-request language selector. That requirement is separate from choosing the orchestration layer.

## Decision

Native NixOS modules are the substrate. Do not adopt Nixarr or mix Nixarr with Nixflix.

The provisional choice is Nixflix, pinned to a tested revision, as the orchestration layer, with native modules for gaps such as Bazarr. This becomes accepted only after a time-boxed spike verifies:

1. evaluation and deployment on aarch64 with the chosen NixOS baseline;
2. Jellyfin libraries, Seerr, Arr, download-client and Recyclarr integration;
3. coexistence with a natively managed Bazarr;
4. service permissions, storage layout and backup coverage;
5. no requirement for root privileges beyond what each service legitimately needs.

If the spike fails, use native modules plus a small idempotent reconciliation layer for the missing cross-service configuration.

## Consequences

- If accepted, Nixflix reduces imperative setup while remaining an external, pinned dependency that must be upgraded deliberately.
- Nixflix's built-in reverse proxy is not needed for public ingress under the Cloudflare private-access design and should be disabled unless a local requirement remains.
- Nixflix's opinionated layout and rapid evolution are risks; upgrades require validation and a rollback path.
- Bazarr remains a native service and needs an explicit connection-management approach.
- Per-request language profiles remain a design item for milestone M5 and must not be assumed solved by the orchestration choice.

## References

- <https://github.com/nix-media-server/nixarr>
- <https://nixarr.com/nixos-options/>
- <https://github.com/kiriwalawren/nixflix>
- <https://kiriwalawren.github.io/nixflix/>
- <https://github.com/seerr-team/seerr/issues/1737>
- <https://trash-guides.info/Radarr/radarr-setup-quality-profiles-french-en/>
