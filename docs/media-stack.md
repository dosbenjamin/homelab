# Permanent media stack configuration

`homelab-pi-media` extends the SD Jellyfin pilot with the full Nixflix stack:
Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, Recyclarr, qBittorrent and native
Bazarr. It uses the same `/srv/homelab-media` data root and
`/var/lib/homelab-media` state root as the pilot. The configuration evaluates
and is intended to replace the temporary test fixtures once verified on the
Pi; it is not activated by the normal `homelab-pi` output and requires
explicit deployment approval.

The existing Jellyfin SD pilot remains the active baseline. The USB media
candidate and the Nixflix acquisition fixtures remain separate outputs until
the USB migration and permanent deployment are approved.

## Storage layout

```text
/srv/homelab-media/
  library/
    movies/.ignore
    tv/.ignore
  downloads/
    torrent/
      radarr/
      sonarr/
/var/lib/homelab-media/
  jellyfin/
  radarr/
  sonarr/
  prowlarr/
  seerr/
  qbittorrent/
  bazarr/
```

Application state stays under `/var/lib/homelab-media`; Recyclarr keeps its
native state under `/var/lib/recyclarr`. Downloads and both Jellyfin libraries
share `/srv/homelab-media` so Radarr and Sonarr can import with hardlinks and
atomic moves. The media roots contain self-ignoring `.ignore` placeholders so
Jellyfin's fresh-state library validation persists the physical folders and
later import notifications can refresh them.

## Service users and permissions

Shared media and download directories are owned by `root:media` with group
write access. Radarr, Sonarr, Jellyfin and qBittorrent use `media` as their
primary group; Bazarr keeps its own group and is added to `media` so it can
write subtitles beside media files. Prowlarr, Seerr and Recyclarr keep their
own service groups and do not need media access. The Nixflix modules declare
the service users, API fleets and reconciliation targets; native Bazarr uses
the NixOS module and the same persistent state root.

All web interfaces bind to loopback; no Nixflix reverse proxy or open firewall
port is declared. Bazarr is explicitly bound to `127.0.0.1` instead of its
upstream wildcard default. The Jellyfin private route remains the only remote
web endpoint configured on the Pi. qBittorrent is loopback-only and uses
`LocalHostAuth = false` for the Arr integration as in the validated trial;
exposing its UI or adding a browser password remains a hardening item.

## Declarative wiring

Nixflix reconciles the service connections from the enabled services:

- Prowlarr applications for Radarr and Sonarr;
- qBittorrent clients in Radarr, Sonarr and Prowlarr, using per-service
  download categories under `/srv/homelab-media/downloads/torrent`;
- Jellyfin libraries `Movies` and `Shows` under
  `/srv/homelab-media/library/{movies,tv}`, including the existing encrypted
  Jellyfin API key and admin password from `secrets/jellyfin-pilot.json`;
- Seerr's Jellyfin connection and Radarr/Sonarr links, with its own API key;
- Recyclarr's default daily 1080p TRaSH baseline for the enabled Arr
  services;
- native Bazarr connected to Radarr and Sonarr over loopback with the same
  API keys, with language profiles left for milestone M5.

No indexers are declared in this production output. Only authorized sources
are added explicitly; the pinned Big Buck Bunny definition remains confined
to the acquisition fixture.

## Encrypted credentials

`secrets/media-stack.json` contains the generated credentials for Radarr,
Sonarr, Prowlarr, Seerr and qBittorrent client authentication, encrypted with
sops and age to the Pi's existing recipient. `secrets/jellyfin-pilot.json`
continues to hold the Jellyfin API key and admin password. As with the other
manifests, plaintext values never enter Git or the Nix store. Retrieve a
credential on the Pi as root only when needed; do not paste decrypted values
into logs or chat.

## Validation and activation

Before activation, build and evaluate from the enrolled Mac:

```sh
nix build --no-link --print-out-paths \
  '.#nixosConfigurations.homelab-pi-media.config.system.build.toplevel'
```

After explicit approval, deploy using the same preflight and rollback
discipline as the temporary trials: record the active and boot system paths,
check free store space, copy or build the closure, and activate the new
configuration. Because switching the shared connector can interrupt SSH, use
a detached transient activation when the connector changes and verify from a
fresh Access SSH session. Check that every readiness target is active, that
no unit failed, that the expected service users and group permissions own the
media paths, that Jellyfin has both libraries and that the Arr, qBittorrent
and Seerr wiring contains exactly one connection each.

For rollback, reactivate the previously recorded baseline system path and
verify a fresh Access SSH session and zero failed units. Application state is
not rolled back with the system closure, so retain the old state paths until
the new configuration is accepted.

## Remaining verification

The configuration is evaluated and built, but still needs an approved live
deployment to verify the full stack permissions, declarative connections,
Recyclarr profiles, Bazarr synchronization and workload behavior on the Pi.
