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
loads the boot profile. Temporary activation can write persistent state,
primarily under `/var/lib/homelab-nixflix-test`. Recyclarr also uses its native
state directory under `/var/lib/recyclarr`. Retain state for diagnosis.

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
offline-uncorrectable sectors. The first extended SMART test ended with
`Aborted by host`. No matching USB reset or disk I/O error was found in the
kernel log. A second extended test was started on the unmounted disk.
Leave the Pi and enclosure powered through the estimated completion time
before querying the result. Check it before migration using
`smartctl -c -l selftest -d sat` as root against
`/dev/disk/by-id/ata-ST2000DM001-1CH164_Z1E66CLJ`. The top extended test
entry must show `Completed without error`. If it aborts again, verify the
drive with a connection that supports its SMART self-tests before migrating.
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

Select one film with an authorized source that can be restricted to the test
release. Record its metadata identity and source before enabling any indexer.
As an openly licensed candidate, the Blender Foundation publishes
[Big Buck Bunny under CC BY 3.0](https://peach.blender.org/about/) and provides
[official downloads](https://peach.blender.org/download/). A downloaded file
can test import and playback. The full automated request test also needs a
verified compatible indexer for the authorized release.

Prowlarr provides an [Internet Archive indexer](https://github.com/Prowlarr/Indexers/blob/master/definitions/v11/internetarchive.yml).
The [candidate item](https://archive.org/details/satplus-big-buck-bunny-2008)
declares the same CC BY 3.0 license and lists an H.264 MP4 and an Archive
torrent. The upstream indexer searches the general archive without a license
filter. Restrict a test adapter to the reviewed item before enabling
automatic grabs. Runtime availability and matching by Radarr are pending.

Use the temporary configuration for the workflow. Record the Seerr request,
its Radarr entry, the Prowlarr search result, qBittorrent completion, Radarr
import and Jellyfin playback. Check the Jellyfin session for direct play.
Keep the network access model described in [ADR 0004](decisions/0004-private-remote-access.md).
