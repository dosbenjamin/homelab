# Temporary Nixflix test on homelab-pi

Use the `homelab-pi-nixflix-test` configuration from the test branch. It
extends the normal Pi configuration, including Access SSH. The normal
`homelab-pi` output remains the boot and recovery configuration. The test
declares no indexers or downloads and needs no Cloudflare changes.

## Build and preflight from the enrolled Mac

Run from the checkout of the test commit with the configured ARM64 builder.

```sh
nix build --no-link --print-out-paths \
  '.#nixosConfigurations.homelab-pi-nixflix-test.config.system.build.toplevel'
ssh benjamin@10.201.0.1 'sudo -n true && df -h /nix/store /var/lib && free -h && readlink -f /run/current-system && readlink -f /nix/var/nix/profiles/system'
```

Record the two system paths and check free space before copying the closure.
Allow space for the closure paths missing on the Pi and for temporary
application state. The earlier isolated build fetched 2.9 GiB unpacked into
its builder store. Actual Pi requirements depend on its existing store paths.

Generate test credentials as root on the Pi. Keep these runtime files for
the duration of the test. The loop preserves an existing set on reruns.

```sh
ssh benjamin@10.201.0.1 'sudo -n sh -s' <<'SH'
set -eu
umask 077
dir=/run/homelab-nixflix-test
install -d -m 0700 "$dir"
for name in jellyfin-key jellyfin-password sonarr-key sonarr-password \
  radarr-key radarr-password prowlarr-key prowlarr-password seerr-key \
  qbittorrent-password; do
  if [ ! -s "$dir/$name" ]; then
    od -An -v -tx1 -N16 /dev/urandom | tr -d ' \n' > "$dir/$name"
  fi
done
SH

nixos-rebuild test --flake "$PWD#homelab-pi-nixflix-test" \
  --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
```

## Verify and return to the baseline

Open a fresh Access SSH session from the Mac. Check sudo, the active and
boot profile paths, failed units, resource usage and the readiness targets.

```sh
ssh benjamin@10.201.0.1 'sudo -n id -u; readlink -f /run/current-system; readlink -f /nix/var/nix/profiles/system; systemctl --failed; systemctl list-units "*-ready.target"; free -h; df -h /nix/store /var/lib'
```

Inspect the readiness-unit logs locally on the Pi if any checks fail. Check
Jellyfin libraries, Seerr links, Arr download clients and Recyclarr sync
before and after restarting application units. Verify Bazarr's ability to
write a subtitle beside a disposable authorized sample. The qBittorrent web
UI is loopback-only and allows local requests without login for this test.

Use the previously recorded active system path to restore the baseline with
`sudo /nix/store/<previous-system>/bin/switch-to-configuration test`, then
verify a fresh Access SSH session. If SSH is unavailable, physical reboot
loads the boot profile. When a switch changes the connector that carries Access
SSH, run it from a detached transient unit such as
`sudo systemd-run --unit=homelab-restore-baseline --no-block .../bin/switch-to-configuration test`
so losing the SSH session cannot interrupt activation, then reconnect and
verify. Temporary activation can write persistent state, primarily under
`/var/lib/homelab-nixflix-test`. Recyclarr also uses its native state directory
under `/var/lib/recyclarr`. Retain state for diagnosis.

## SD pilot with encrypted credentials

The `homelab-pi-jellyfin-pilot` output starts Jellyfin on loopback with
two libraries under `/srv/homelab-media` and state under
`/var/lib/homelab-media`. The two credentials in
`secrets/jellyfin-pilot.json` are encrypted to the Pi recipient. sops-nix
decrypts them on the Pi. The confined API-key helper reads its one key
through a systemd credential and retains the upstream restart and injection
ordering. The regular provisioning image uses the base `homelab-pi` output.

Build from the enrolled Mac using the configured ARM64 builder. Record the
active and boot system paths using the preflight command above. Activate the
pilot only as a temporary generation for the initial verification.

```sh
nix build --no-link --print-out-paths \
  '.#nixosConfigurations.homelab-pi-jellyfin-pilot.config.system.build.toplevel'
nixos-rebuild test --flake "$PWD#homelab-pi-jellyfin-pilot" \
  --target-host benjamin@10.201.0.1 --elevate=sudo --no-reexec
ssh benjamin@10.201.0.1 '
  sudo -n test -s /run/secrets/media-jellyfin-api &&
  sudo -n test -s /run/secrets/media-jellyfin-admin &&
  systemctl is-active jellyfin.service jellyfin-ready.target &&
  systemctl --failed --no-pager
'
```

Check the local authenticated Jellyfin API, both library paths and the
loopback listeners before enabling the private web route. Use the recorded
baseline system path for rollback. Keep the pilot password on the trusted
client and avoid copying either decrypted value into logs or chat.

The Pi pilot authenticated the admin password and used the API key to list
Movies and Shows at their declared paths. The initial TCP listener was `127.0.0.1:8096`. The web route trial adds
`10.201.0.2:8096` on loopback. Before adding the Cloudflare route, confirm
that OpenSSH still works over Access, and test the Jellyfin endpoint from
the Pi itself.

```sh
ssh benjamin@10.201.0.1 '
  ss -ltn "sport = :8096"
  /nix/store/8mwldyl5zxq9vp2db3dpfwdajb0wbypg-curl-8.23.0-bin/bin/curl \
    -fsS --max-time 10 --noproxy "*" http://10.201.0.2:8096/System/Info/Public
'
```

Cloudflare-side setup is external to the flake. The pilot route
is `10.201.0.2/32` on `Homelab Pi`. Verify WARP reachability using
`/System/Info/Public` first, then verify the web login and playback from one
enrolled client. Remove the trial route if reverting the pilot.
See [ADR 0004](decisions/0004-private-remote-access.md#jellyfin-web-pilot).

## USB media migration

The dedicated USB disk is a 2 TB Seagate ST2000DM001-1CH164, serial
`Z1E66CLJ`, in an Intenso enclosure. The operator approved formatting its
unmounted partition. It now contains ext4 with label `HOMELAB_MEDIA` and
UUID `2d046c36-2fa3-4c82-b50e-f76deb1e5294`. The Pi still boots from the
SD, and the USB partition is unmounted. The SD media tree was 58 MiB at
preflight.

Pre-migration checks found a clean, never-mounted ext4 filesystem with
4 KiB blocks, journaling enabled and zero reserved blocks. The link
negotiated USB SuperSpeed at 5 Gbit/s. SMART attributes were readable
through the enclosure, but the overall ATA status response was incomplete.
The drive reported 56,616 power-on hours and zero reallocated, pending or
offline-uncorrectable sectors. Both extended SMART tests through the current
enclosure ended with `Aborted by host` at 90% remaining. The first attempt
had no matching USB reset or disk I/O error in the kernel log. Verify the
drive with a connection that supports its SMART self-tests before migrating.
Check the result using
`smartctl -c -l selftest -d sat` as root against
`/dev/disk/by-id/ata-ST2000DM001-1CH164_Z1E66CLJ`. The top extended test
entry must show `Completed without error`.
At cutover, use `noatime` for the media mount to avoid access-time writes
during reads. Keep ext4 journaling and the other performance defaults.

1. For the migration window, record the active and boot generations and
   verify a fresh Access SSH session. Stop Jellyfin and all other writers
   to `/srv/homelab-media` that are active at the time.
2. Mount the USB partition by UUID at a separate staging directory. Copy
   the entire SD media tree in one root `rsync -aHAX --numeric-ids` pass,
   using trailing slashes on the source and destination. Compare with
   a checksum dry run using the same options plus `--dry-run --checksum
   --itemize-changes`. Unmount the staging mount after verification.
3. Use the `homelab-pi-jellyfin-usb` output for the candidate. It declares the
   UUID mount at `/srv/homelab-media` and gates Jellyfin and the media-directory
   initializer on it. Application state stays on the SD. Test that boot and
   Access SSH work without the USB disk and that the SD media tree receives
   no writes from these units while the mount is absent.
4. With explicit deployment approval and a verified rollback path, test the
   candidate. Confirm the mounted UUID, filesystem identity for downloads
   and both libraries, hardlink
   creation and permissions under the actual service users. Verify
   Jellyfin still finds the libraries. For rollback, stop the writers and
   unmount the USB before starting the previous configuration against the
   retained SD tree. Copy back any new data explicitly if needed.

## Authorized-media workflow

The acquisition fixture uses `homelab-pi-nixflix-acquisition-test`, with
fresh application state under `/var/lib/homelab-nixflix-acquisition-test`
and the same temporary credential preflight as the base trial. It leaves
Recyclarr disabled so the acquisition trial uses the fresh Arr profiles
and does not share Recyclarr state.

The shared reviewed Prowlarr indexer definition pins the
[reviewed Internet Archive item](https://archive.org/details/satplus-big-buck-bunny-2008)
for [Big Buck Bunny (2008), CC BY 3.0](https://peach.blender.org/about/),
TMDB ID `10378`. Every query sent to Internet Archive uses that exact
identifier, and the definition returns a fixed torrent URL. It identifies
itself with a scoped `HomelabAcquisition/1.0` User-Agent because Archive.org
tarpits Prowlarr's default agent. Prowlarr filters the result against the
search terms. The feed's peer counts are placeholders. Both the acquisition
fixture and the permanent `homelab-pi-media` output load this same definition.

Jellyfin skips empty top-level library roots during validation, so the
physical `movies` and `tv` folders were never persisted on a fresh state.
Without those folders, a Radarr update notification has no existing item to
refresh and real-time monitoring has no persisted folder to watch. The test
configuration therefore seeds a self-ignoring `.ignore` file in both media
roots before the first library scan. The placeholder is owned by the library
group, ignored by Jellyfin's resolver, and keeps the bundled Arr update
notification path without overriding Nixflix's real-time monitor default.

After explicit approval, temporarily activate the acquisition fixture using
the base trial's build, preflight and rollback procedure with the acquisition
output name. Use a fresh fixture state for the first run. Before making a
request, confirm that `.ignore` exists in both media roots, Prowlarr loaded
exactly one indexer, that a search for Big Buck Bunny returns the pinned
release and that an unrelated movie returns no results. Verify the indexer
appears in Radarr. Confirm Jellyfin's initial library scan completed with
physical library folders present, and that both libraries use Nixflix's
default update configuration.

Submit the request in Seerr and record its Radarr entry, Prowlarr result,
completed qBittorrent download, automatic Radarr import and automatic Jellyfin
discovery without a manual refresh. Confirm the Jellyfin stream matches the
original file and that no manual grab, download or import was needed. After a
restart, verify the existing wiring and indexer remain available without
duplicate records. Record any profile, filename or availability rejection and
restore the prior generation. Keep the network access model described in
[ADR 0004](decisions/0004-private-remote-access.md).

### Pi acquisition trial results

- The first trial established the request, grab, download, import and
  in-place restart path, but not automatic Jellyfin discovery: the movie
  appeared only after an explicit library refresh. Retained Jellyfin state
  and the v12.4 `LibraryMonitor` and `Folder` paths showed that empty
  top-level roots were skipped, so no physical library folder existed for
  the file-change refresher to find. The configuration now seeds
  self-ignoring `.ignore` placeholders in both media roots and leaves the
  real-time monitor at the Nixflix default.
- On 2026-12-26 the rebuilt fixture ran with fresh state under
  `/var/lib/homelab-nixflix-acquisition-test`; the earlier trial state was
  retained at `/var/lib/homelab-nixflix-acquisition-test-trial1`. The
  placeholders existed in both media roots before the first library scan,
  Jellyfin persisted the physical `movies` and `tv` folders under its
  library roots, and both libraries kept `EnableRealtimeMonitor=false`.
- Prowlarr loaded exactly one indexer. A Big Buck Bunny search returned the
  pinned release and an unrelated Sintel search returned zero. Radarr had
  one Torznab indexer with automatic search, interactive search and RSS
  enabled.
- Seerr approved request 1 for TMDB `10378` at 14:40:27Z. Radarr added the
  movie at 14:40:30Z, automatically grabbed the release at 14:40:36Z,
  qBittorrent completed the download, and Radarr imported the
  59,960,101-byte MP4 at 14:43:35Z to
  `/var/lib/homelab-nixflix-acquisition-test/media/movies/Big Buck Bunny (2008)/satplus-big-buck-bunny-2008.mp4`.
  The import and qBittorrent download were hardlinked to the same inode
  (link count 2) with SHA-256
  `d12748db92b2b443ca514672108ad9899d19ff08b25160c7ea183bf11096eed8`.
- Jellyfin automatically refreshed the `movies` library at 14:44:36Z,
  61 seconds after the import, and created Big Buck Bunny (2008) as item
  `c9afd9a647f7d6236734f1726fb33357` with TMDB `10378` and IMDb
  `tt1254207`, without any manual refresh or scan. Its static stream
  returned the same SHA-256. Seerr then reported the request and media as
  available (status 5) with that Jellyfin item ID.
- Restarting Jellyfin, Radarr, Sonarr, Prowlarr, Seerr, qBittorrent and
  Bazarr in place returned every readiness target to active with no failed
  units. API checks still found exactly one Prowlarr indexer, two Prowlarr
  applications (Radarr and Sonarr), one Radarr indexer, one Radarr
  qBittorrent client, one imported Radarr movie, one Seerr Radarr
  connection and the same available request, and two Jellyfin libraries
  with the same movie. Sonarr had its qBittorrent client and no indexer,
  as expected for the movie-only definition.
- The previous baseline generation was restored after the trial. A direct
  switch interrupted SSH when it stopped the shared connector; after a
  reboot restored access, the switch was completed from a detached
  transient systemd unit. A fresh Access SSH check confirmed sudo,
  active Jellyfin, zero failed units and both retained state directories.
