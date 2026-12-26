# 0002: Media stack orchestration

- Status: Accepted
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

Adopt Nixflix v7.1.0 at revision `0806252` as the orchestration layer
with native Bazarr. The Pi trials verified ARM64 activation, service wiring,
library permissions, isolated restoration and original-stream delivery.
The dedicated Jellyfin bootstrap helper may retain its root systemd restart
authority with the confinement verified below. Keep the Jellyfin daemon and
its key-writing pre-start hook under the Jellyfin service user.

This decision selects the orchestration layer. The production configuration
uses encrypted media credentials, persistent storage paths and approved
sources. Automated acquisition through a scoped indexer and enrolled-client
playback were delivered and verified in the temporary fixture and the
production deployment; see the [verified media stack](../media-stack.md#verified-on-pi-2026-12-26).

## Consequences

- Nixflix reduces imperative setup while remaining an external, pinned dependency that must be upgraded deliberately.
- Nixflix's built-in reverse proxy is not needed for public ingress under the Cloudflare private-access design and should be disabled unless a local requirement remains.
- Nixflix's opinionated layout and rapid evolution are risks; upgrades require validation and a rollback path.
- Bazarr remains a native service and needs an explicit connection-management approach.
- Per-request language profiles remain a design item for milestone M5 and must not be assumed solved by the orchestration choice.

## Compatibility spike (2026-12-26)

The isolated configuration evaluated and built an `aarch64-linux` NixOS system
using the repository's nixpkgs pin
`a70507a5bf7d2cf17e49402ec3da4471a4d2867d` and
[Nixflix v7.1.0 at `0806252`](https://github.com/kiriwalawren/nixflix/tree/0806252ef6240012edcdbbe673993e6810b6e607).
It enabled Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, Recyclarr, qBittorrent and
native Bazarr together. The fixture declared movie and series directories and
used placeholder runtime credential paths. Both reverse proxies were disabled
and the evaluated firewall had empty TCP and UDP allowlists. The host nixpkgs
pin was used to construct the system. Nixflix kept its upstream input lock.
The closure was built locally with `nix build --no-link`. Temporary Pi trials supplied runtime evidence; the production verification is recorded in the [media stack configuration](../media-stack.md#verified-on-pi-2026-12-26).

The main application units declare dedicated service users. Bazarr defaults
to its own group, so access to media and permission to write subtitles still
need testing. The
[Jellyfin API-key bootstrap](https://github.com/kiriwalawren/nixflix/blob/0806252ef6240012edcdbbe673993e6810b6e607/modules/jellyfin/apiKeyService.nix)
includes a root oneshot that checks the SQLite database and restarts Jellyfin
when the key needs to be injected. Jellyfin's pre-start hook writes the key
directly to SQLite. The pinned service definitions keep the web daemon under the Jellyfin user.
The root helper checks the stored API key and restarts the daemon when needed.
The pre-start SQL write depends on Jellyfin's internal schema. Recheck first
boot and restart against that schema when upgrading Jellyfin or Nixflix.

Temporary Pi trials validated ARM64 activation, initial API wiring, isolated
restore, encrypted credentials, the confined Jellyfin API-key bootstrap helper
and authorized acquisition. Those temporary outputs and fixtures have been
retired after production verification; their detailed results remain in Git
history and the production results are recorded in the
[media stack configuration](../media-stack.md#verified-on-pi-2026-12-26).
See [systemd execution environment](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html).

## References

- <https://github.com/nix-media-server/nixarr>
- <https://nixarr.com/nixos-options/>
- <https://github.com/kiriwalawren/nixflix>
- <https://kiriwalawren.github.io/nixflix/>
- <https://github.com/seerr-team/seerr/issues/1737>
- <https://trash-guides.info/Radarr/radarr-setup-quality-profiles-french-en/>
