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

The only indexer declared for production is the reviewed Big Buck Bunny
definition in `tests/indexers/homelab-big-buck-bunny.yml`. It pins the
Internet Archive item `satplus-big-buck-bunny-2008` for Big Buck Bunny (2008),
TMDB ID `10378`, and returns no unrelated results. The acquisition fixture
imports the same definition; no broader source is configured. Add another
source only after reviewing and authorizing it explicitly.

## Encrypted credentials

`secrets/media-stack.json` contains the generated credentials for Radarr,
Sonarr, Prowlarr, Seerr and qBittorrent client authentication, encrypted with
sops and age to the Pi's existing recipient. `secrets/jellyfin-pilot.json`
continues to hold the Jellyfin API key and admin password. As with the other
manifests, plaintext values never enter Git or the Nix store. Retrieve a
credential on the Pi as root only when needed; do not paste decrypted values
into logs or chat.

## Backup and operational procedures

Configuration and encrypted secret manifests are versioned in Git. The Pi's
age private identity is backed up separately with `age -p` as described in
[installation and recovery](installation-and-recovery.md#age-identities-and-recovery);
without it the deployed media credentials cannot be decrypted.

Application state lives under `/var/lib/homelab-media` (Jellyfin, Radarr,
Sonarr, Prowlarr, Seerr, qBittorrent and Bazarr) and under `/var/lib/recyclarr`.
Run the state backup from the enrolled Mac; it stops the media application
services, streams both state directories as a consistent snapshot and encrypts
the stream to the Pi age recipient before restarting the services:

```sh
nix shell --inputs-from . nixpkgs#age -c \
  ./scripts/backup-media-state.sh "$HOME/homelab-media-state.tar.age"
```

The archive does not include the media library or downloads under
`/srv/homelab-media`; those are re-obtainable from authorized sources. Keep
the backup and the separately protected Pi age identity recoverable together.
The backup records the configuration commit in its output so the matching Git
revision can be checked out for a restore.

To restore, stop the application services, decrypt the archive with the Pi age
identity (or its restored passphrase-encrypted backup), extract it as root at
`/` preserving ownership and permissions, then start the services:

```sh
age -d -i /path/to/pi-age-identity homelab-media-state.tar.age |
  ssh benjamin@10.201.0.1 'sudo -n tar -C / -xpf -'
```

Restart Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, qBittorrent, Bazarr and
Recyclarr after extraction, then check failed units, readiness targets, library
paths and service connections before accepting the restore. Do not restore
application state while the services are running.

For routine operation, inspect failed units and media ownership/permissions,
verify that the shared service group can write to both library roots, and
confirm `prowlarr-indexers` loaded exactly the reviewed Big Buck Bunny indexer.
Use the [installation and recovery](installation-and-recovery.md) procedures
for host rebuilds, Access SSH, and rollback.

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
Recyclarr profiles, Bazarr synchronization, the scoped indexer, state backup
and workload behavior on the Pi.
