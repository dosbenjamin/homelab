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
