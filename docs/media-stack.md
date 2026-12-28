# Permanent media stack configuration

`homelab-pi-media` composes the base host configuration with the private
Jellyfin module and the full Nixflix stack: Jellyfin, Radarr, Sonarr, Prowlarr,
Seerr, Recyclarr, qBittorrent and native Bazarr. It uses the
`/srv/homelab-media` data root and `/var/lib/homelab-media` state root and is
The production output active on the Pi since 2026-12-27 is
`homelab-pi-jellyfin-usb`, which extends `homelab-pi-media` with the USB media
mount at `/srv/homelab-media` (ext4 `HOMELAB_MEDIA`, UUID
`2d046c36-2fa3-4c82-b50e-f76deb1e5294`, `noatime`). `homelab-pi-media` remains
the SD-only configuration retained for rollback. The normal `homelab-pi` output
remains the base provisioning and recovery configuration. Application state
remains on the SD under `/var/lib/homelab-media`; the previous SD media copy is
retained as rollback until the migration is fully accepted.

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

## USB media migration

The dedicated USB disk is a 2 TB Seagate ST2000DM001-1CH164, serial
`Z1E66CLJ`, in an Intenso enclosure. The operator approved formatting its
unmounted partition. It contains ext4 with label `HOMELAB_MEDIA` and UUID
`2d046c36-2fa3-4c82-b50e-f76deb1e5294`. The Pi boots from the SD, with
`/srv/homelab-media` mounted from this USB partition since 2026-12-27
(`noatime`). The SD media tree was 58 MiB at preflight and is retained as the
rollback copy.

Pre-migration checks found a clean, never-mounted ext4 filesystem with
4 KiB blocks, journaling enabled and zero reserved blocks. The link
negotiated USB SuperSpeed at 5 Gbit/s. SMART attributes were readable
through the enclosure, but the overall ATA status response was incomplete.
The drive reported 56,616 power-on hours and zero reallocated, pending or
offline-uncorrectable sectors. On this Intenso enclosure the extended SMART
test repeatedly ended with `Aborted by host` at 90% remaining after 6–11
minutes; disabling USB3 U1/U2 was not possible at runtime. Polling SMART
status every 60 s during the test kept the bridge active and the extended
offline test then completed without error on 2026-12-27 at 04:26:55
(`Completed without error`, `PASSED`, zero reallocated/pending/uncorrectable
sectors). A short offline test also completed without error, and a full
read-only `badblocks -b 4096 -sv` pass finished on 2026-12-27 at 00:40 with
`Pass completed, 0 bad blocks found`. Verify any new result using
`smartctl -c -l selftest -d sat` as root against
`/dev/disk/by-id/ata-ST2000DM001-1CH164_Z1E66CLJ`; the top extended test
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
   UUID mount at `/srv/homelab-media` and gates every media writer (Jellyfin,
   Radarr, Sonarr, qBittorrent, Bazarr) and the media-directory initializer on
   it. Application state stays on the SD. Test that boot and Access SSH work
   without the USB disk and that the SD media tree receives no writes from
   these units while the mount is absent.
4. With explicit deployment approval and a verified rollback path, test the
   candidate. Confirm the mounted UUID, filesystem identity for downloads
   and both libraries, hardlink creation and permissions under the actual
   service users. Verify Jellyfin still finds the libraries. For rollback, stop
   the writers and unmount the USB before starting the previous configuration
   against the retained SD tree. Copy back any new data explicitly if needed.

Migration was executed on 2026-12-27: writers were stopped, the SD media tree
was copied to the USB staging mount with
`rsync -aHAX --numeric-ids` (12,377,340,195 bytes transferred, hardlinks
preserved), the checksum dry-run with `--dry-run --checksum
--itemize-changes` returned no changes, and the staging mount was unmounted.
`homelab-pi-jellyfin-usb` was activated as generation 22 with the writer
gating, mounting `/dev/sda1` at `/srv/homelab-media` (`rw,noatime`). Radarr
imported Brazil at 2026-12-27 11:15 CET into the USB library; Jellyfin saw the
movie after a library refresh with embedded French subtitle stream `fra`.
Daaaaaalí! kept its hardlink (inode link count 2) across the move. The SD
media copy remains untouched under the mount for rollback.

## Service users and permissions

Shared media and download directories are owned by `root:media` with group
write access. Radarr, Sonarr, Jellyfin and qBittorrent use `media` as their
primary group; Bazarr keeps its own group and is added to `media` so it can
write subtitles beside media files. Prowlarr, Seerr and Recyclarr keep their
own service groups and do not need media access. The Nixflix modules declare
the service users, API fleets and reconciliation targets; native Bazarr uses
the NixOS module and the same persistent state root.

Web interfaces keep loopback bindings; no Nixflix reverse proxy is declared.
Bazarr is explicitly bound to `127.0.0.1` instead of its upstream wildcard
default. Since 2026-12-27 Jellyfin binds all IPv4 interfaces (`0.0.0.0:8096`)
and Seerr binds the dedicated WARP web address `10.201.0.2:5055`; on `end0`
only Jellyfin TCP 8096 is allowed for local playback/casting, while Seerr and
SSH remain unavailable from the LAN. qBittorrent is loopback-only and uses
`LocalHostAuth = false` for the Arr integration as in the validated trial;
exposing its UI or adding a browser password remains a hardening item.

## Declarative wiring

Nixflix reconciles the service connections from the enabled services:

- Prowlarr applications for Radarr and Sonarr;
- qBittorrent clients in Radarr, Sonarr and Prowlarr, using per-service
  download categories under `/srv/homelab-media/downloads/torrent`;
- Jellyfin libraries `Movies` and `Shows` under
  `/srv/homelab-media/library/{movies,tv}`, including the existing encrypted
  Jellyfin API key and admin password from `secrets/jellyfin.json`;
- Seerr's Jellyfin connection and Radarr/Sonarr links, with its own API key;
- Recyclarr syncs the French TRaSH profiles `VOSTFR 1080p` and `VF 1080p` for
  Radarr and Sonarr, with VFF and VF2 scored at 101 in `VF 1080p` and VFQ left
  at 0 as fallback; see [ADR 0008](decisions/0008-language-profiles.md). Seerr
  uses `VOSTFR 1080p` as the default profile on both servers and `VF 1080p` is
  selectable per request through Advanced Options. The profile
  [quality definitions](#language-profiles-2026-12-26) use the TRaSH `movie`
  and `series` sizes; the M4 sample-size override is gone;
- native Bazarr connected to Radarr and Sonarr over loopback with the same
  API keys; see [Subtitles and playback preferences](#subtitles-and-playback-preferences).

The production indexers are the operator-authorized public and free sources in
`hosts/homelab-pi/public-indexers.nix`: `YTS`, `Torrent9`, `World-torrent`,
`The Pirate Bay`, `LimeTorrents` and `EZTV`. They need no accounts, API keys
or tracker credentials. `World-torrent` was explicitly authorized and added
on 2026-12-27 after the public French-indexer inventory; it was created by the
Prowlarr reconciliation and synced automatically to Radarr and Sonarr. Test
queries returned French/multi releases (e.g. searching `Reine des neiges 2`
returned `Frozen.2.2019.MULTi.1080p.BluRay...` and
`Frozen.2.2019.FRENCH.720p.BluRay...`). `EZTV` is tagged `flaresolverr` and reconciled with the local
FlareSolverr proxy because Cloudflare blocks direct requests. `1337x` is
deliberately absent: the Pi's DNS resolves the definition's base URLs to a
national block page with a mismatched TLS certificate. Add another source only
after reviewing and authorizing it explicitly.

### Public indexers verification (2026-12-26)

`homelab-pi-media` was deployed as generation 17
(`/nix/store/z7n5pivwd6skakry6wcj5awxss4plkds-nixos-system-homelab-pi-26.11.20261223.a70507a`)
while generation 13 remained booted. `prowlarr-indexers.service`,
`prowlarr-indexer-proxies.service`, `flaresolverr.service` and all readiness
targets were active with no failed units.

- Prowlarr's `testall` reported all five indexers valid: YTS, Torrent9, The
  Pirate Bay, LimeTorrents and EZTV. EZTV's tag routes it through the
  FlareSolverr proxy on `127.0.0.1:8191`; the other indexers are untagged and
  sync to the untagged Radarr and Sonarr applications.
- Radarr contains `YTS`, `Torrent9` and `The Pirate Bay`; Sonarr contains
  `EZTV`, `LimeTorrents`, `Torrent9` and `The Pirate Bay`, all synced from
  Prowlarr with RSS, automatic and interactive search enabled.
- The M4 `Homelab Big Buck Bunny` test indexer and its custom definition were
  retired from `hosts/`, Prowlarr, Radarr and Sonarr, and the stale definition
  file was removed from the Pi. The existing Big Buck Bunny library item stays
  in Jellyfin.
- FlareSolverr runs headless Chromium on the Pi. With the full stack running,
  memory use was about 2.0 GiB of 3.7 GiB with roughly 1.7 GiB available and no
  swap; the FlareSolverr and Chromium processes accounted for about 440 MB RSS.
  EZTV requests take longer because they traverse the headless browser.

### Language profiles verification (2026-12-26)

`homelab-pi-media` was deployed as generation 18
(`/nix/store/70gy7cgxrmgikybjc9n01hvcvy3y185i-nixos-system-homelab-pi-26.11.20261223.a70507a`)
while generation 13 remained booted. During the first activation the Seerr
Radarr/Sonarr integration services ran before Recyclarr finished creating the
new profiles and failed; restarting those two oneshot services after the
profiles existed succeeded, and a follow-up switch completed cleanly.

- Recyclarr created `VOSTFR 1080p` and `VF 1080p` in both Radarr and Sonarr and
  synced the French TRaSH custom formats. Radarr's `VOSTFR 1080p` uses language
  `Original` with `VOSTFR` at 1000 and `Language: Not Original` at -10000;
  `VF 1080p` uses language `French` with VFF and VF2 at 101,
  `Language: Original + French` at 500 and `Language: Not French` at -10000.
  Sonarr matches without the Radarr language field. Both profiles allow the
  1080p Bluray/WEB quality group and use the TRaSH quality definitions
  (`movie` for Radarr, `series` for Sonarr).
- Seerr's Radarr and Sonarr servers point at `VOSTFR 1080p` (profile ID 8) as
  their default; `VF 1080p` remains available through the per-request
  Advanced Options.
- The previous profiles (`Any`, `SD`, `HD-720p`, `HD-1080p`, `Ultra-HD`,
  `HD - 720p/1080p`, `[SQP] SQP-1 (1080p)` in Radarr and
  `WEB-1080p (Alternative)` in Sonarr) remain present but are not Seerr
  defaults. No 4K, MULTi.VO or duplicate Seerr server entries were added.

## Subtitles and playback preferences

Bazarr uses the declared API key in `secrets/bazarr-api.json` (encrypted with
sops/age to the Pi recipient). The free subtitle providers enabled without
accounts are `soustitreseu`, `subf2m`, `subvault`, `embeddedsubtitles`,
`tvsubtitles`, `bsplayer` and `yifysubtitles`; `subf2m` needs the declared
browser user agent. OpenSubtitles/SubDL/Subsource and other providers that
require an account, API key or captcha are not enabled. Embedded subtitle
extraction is enabled.

`bazarr-subtitles.service` reconciles through the Bazarr API, idempotently:

- French (`fr`) as the only enabled subtitle language;
- one language profile `Français (VOSTFR/VF)` (profile ID 1), set as the default
  for movies and series. Its first entry downloads full French subtitles only
  when the audio is not French (`audio_exclude` on French); its second entry
  downloads forced French subtitles only when the audio is French
  (`audio_only_include` on French), with cutoff on that entry;
- any existing movies or series without a profile are backfilled to profile 1.

Jellyfin's `admin` user is reconciled through the API by
`jellyfin-subtitle-preferences.service` with `SubtitleLanguagePreference=fra`
and `SubtitleMode=Smart`: French subtitles are selected when the audio is not
French, while French audio uses forced subtitles only. Other Jellyfin users are
not modified.

### Subtitles verification (2026-12-26)

`homelab-pi-media` was deployed through generations 19–21 (current
`/nix/store/czglif0n2g6j3b4qh3xlj2jslq84q92y-nixos-system-homelab-pi-26.11.20261223.a70507a`)
while generation 13 remained booted.

- `bazarr-subtitles.service` and `jellyfin-subtitle-preferences.service` are
  active with no failed units. Bazarr startup takes about 40–120 seconds, so
  the reconciliation service waits for the API with a 300-second timeout.
- Bazarr returns the single `Français (VOSTFR/VF)` profile with the two French
  entries, French is the only enabled language, all seven providers report
  `Good` after resetting the initial `subf2m` configuration throttle, the movie
  and series default profiles are `1`, and the existing Big Buck Bunny movie was
  backfilled to profile 1 with French listed as missing.
- Jellyfin's `admin` user returns `SubtitleLanguagePreference=fra` and
  `SubtitleMode=Smart`. The sample had no subtitle tracks; end-to-end
  VOSTFR/VF verification with real requests is recorded below.

### Choosing VOSTFR or VF in Seerr

1. Open Seerr and select a movie or series as usual: the request goes to
   `VOSTFR 1080p` by default.
2. For a French dub, open **Advanced Options** on the request, choose the
   `VF 1080p` quality profile, then submit.
3. Radarr/Sonarr acquire the release according to the French TRaSH custom
   formats. Bazarr supplies missing French subtitles: full French subtitles for
   VOSTFR audio and forced French subtitles for French audio when available,
   and Jellyfin's Smart subtitle mode selects them during playback.

Limitations: the choice is a quality profile, not a dedicated language field;
the profile is fixed on an existing request and changing it requires manual
arrangement; VFF/VFQ detection relies on release naming and indexer metadata;
public/free indexers and subtitle providers have limited French coverage and
provider rate limits; MULTi.VO and other Jellyfin users are out of scope.

## Flexible profiles and manual 4K fallback (2026-12-27)

See [ADR 0013](decisions/0013-relaxed-french-profiles-and-manual-4k.md).
`VOSTFR 1080p` remains the Seerr default; both 1080p profiles now allow
`Bluray-720p` and the `WEB 720p` group as lower-priority fallbacks with lower
minimum sizes (Radarr `quality_definition` overrides: `Bluray-1080p` 15,
1080p WEB 5, `Bluray-720p` 8, 720p WEB 3 MB/min). The official TRaSH French UHD
profiles are synchronized as manual profiles in Radarr and Sonarr:

- `VOSTFR 4K` (Radarr profile 10, Sonarr profile 10) — only the
  `Bluray|WEB 2160p` group is allowed;
- `VF 4K` (Radarr profile 11, Sonarr profile 11) — only 2160p, with VFF/VF2
  score 101.

`VF 1080p` and `VF 4K` remain strict about French audio; 720p and 4K are never
selected automatically. 2K/1440p is not a standard Radarr/Sonarr quality tier
and has no separate profile. Seerr exposes all four profiles through its
Radarr/Sonarr profile API; requests remain manual.

A read-only diagnostic command is installed on the Pi:

```sh
ssh benjamin@10.201.0.1 'sudo -n homelab-media-diagnose movie "Frozen II"'
ssh benjamin@10.201.0.1 'sudo -n homelab-media-diagnose series "<titre>"'
```

It lists the current profile, release count, rejection reasons, French/multi
candidates and approved releases for the current profile. Adding French
indexers requires explicit operator approval; `World-torrent` is the only new
public French indexer approved so far. Prowlarr still reports the EZTV
definition error and several indexer availability warnings.

## Deterministic Telegram media bot

The dedicated Telegram bot is defined in `hosts/homelab-pi/media-bot.nix`
(Python script `media-bot.py`) and follows
[ADR 0014](decisions/0014-deterministic-telegram-media-bot.md). It has no AI
or model credentials, runs as a DynamicUser systemd service with outbound
Telegram long polling only, and accepts commands only from its configured
chat ID. Commands and replies are English.

Create a dedicated bot (for example username `benjamin_homelab_media_bot`) in
`@BotFather`, send it a private message, then from the Mac checkout run:

```sh
nix shell --inputs-from . nixpkgs#sops -c \
  ./scripts/create-media-bot-secrets.sh
git add secrets/media-bot.json
```

The service is enabled by `secrets/media-bot.json` and injected with Seerr,
Prowlarr, Radarr, Sonarr and qBittorrent credentials through a root-only
rendered environment file.

Commands:

- `/request <title> [vostfr|vf|vostfr4k|vf4k] [seasons]` — search Seerr/TMDB,
  rank localized results, choose a result and profile, select series seasons
  (missing seasons preselected, `All missing` shortcut), confirm, then create
  the official Seerr request. Default profile is `VOSTFR 1080p`, except
  titles whose original language is French (`originalLanguage=fr` from
  Seerr/TMDB), which default to `VF 1080p` and skip the profile keyboard unless
  a profile is passed explicitly; series seasons can be e.g. `1,2` or `all`.
- `/status [title]` — print Seerr request/media status, Radarr/Sonarr library
  and queue state, qBittorrent progress and pending bot grabs. Imported movies
  show `Availability: available in Seerr/Jellyfin`; complete torrents show
  `100.0% complete` (or `seeding, no peers` for `stalledUP`) instead of the
  qBittorrent infinite ETA (`8640000`).
- `/find <title> [profile] [season]` — fallback localized Prowlarr search
  (requires an existing Seerr request from `/request`, including the season
  for series) using alternate titles, Roman/Arabic numeral variants (`II`/`2`)
  and with/without-year variants, strictly matched to the target title/year.
  When the profile is omitted it uses the Radarr/Sonarr item's quality profile;
  if none is available it falls back to `VF 1080p` for French-original titles
  and `VOSTFR 1080p` otherwise. Each candidate shows
  `MATCHES PROFILE`, `PROFILE RELAXED` (e.g. 720p
  fallback) or `BYPASS REQUIRED` with reasons (language, quality, FR LQ group,
  size, seeders, ambiguous MULTI, codec). Series `/find` requires a season
  number and matches season packs. Selecting a release requires confirmation;
  bypass releases require a second explicit confirmation before a qBittorrent
  grab in the `radarr`/`sonarr` category and tracking to import. A movie
  already imported by Radarr or active in its queue is not offered for a
  manual grab. Grabs are idempotent: an existing qBittorrent torrent matched
  by normalized title or infohash, or an HTTP 409/`Fails.` response for a
  torrent that already exists, is reported as already present and tracked
  instead of failing.
- `/cancel <title>` — cancel an active Seerr request for a movie or series
  after inline confirmation. It lists the exact qBittorrent torrents, Arr queue
  entries and Radarr/Sonarr changes first, then deletes incomplete torrents
  with files, clears the queue entries and removes the Radarr movie or Sonarr
  series. For series it unmonitors cancelled seasons when another Seerr request
  or imported season remains; otherwise it deletes the unused series. It
  deletes the Seerr request and, when no other request uses it, the Seerr media
  record. Titles already imported or available in Seerr/Jellyfin are refused so
  library media is never deleted. No-argument `/cancel` still cancels the
  current pending interactive action.
- `/diagnose <title>` — Radarr/Sonarr release-search rejection summary.
- `/confirm`, `/cancel`, `/cancel <title>`, `/help`.

The command `sudo -n homelab-media-bot --once "<command>"` on the Pi runs one
command without Telegram for diagnostics.

## M5 end-to-end verification (2026-12-27)

Two requests were made through Seerr to validate both language profiles:

- **VOSTFR** — request 3 for Brazil (1985), TMDB 68, default profile
  `VOSTFR 1080p` (ID 8). Radarr grabbed
  `Brazil 1985 1080p DSNP WEB-DL H264 SDR AAC 2 0 English -HONE` from The
  Pirate Bay with custom-format score 1700. After the USB migration Radarr
  imported it as
  `Brazil (1985) - [DSNP][WEBDL-1080p][AAC 2.0][h264]-HONE.mkv`; the file
  contains embedded French subtitles and English audio. Bazarr found the
  embedded French subtitle for profile 1, and Jellyfin's Smart mode selected
  the French subtitle stream (index 9) with `SubtitleLanguagePreference=fra`.
  The operator confirmed playback on Chromecast using the LAN URL with the
  correct French subtitles. Jellyfin's session showed direct video and audio
  with only a container remux (`ContainerNotSupported`, MKV to MP4), not a
  heavy transcode.
- **VF** — request 4 for Daaaaaalí! (2024), TMDB 1045770, selected profile
  `VF 1080p` (ID 9) through Advanced Options. Radarr grabbed
  `Daaaaaali.2024.FRENCH.1080p.WEB-DL.H264-Slay3R.mkv` from The Pirate Bay
  with custom-format score 1650; the audio track is titled
  `VFF - French - Dolby Digital - 5.1 - Default`, confirming a VFF release.
  It imported as
  `Daaaaaali! (2024) - [WEBDL-1080p][AC3 5.1][h264]-Slay3R.mkv`. Bazarr
  assigned profile 1 and listed only forced French subtitles as missing; none
  were required for this French film. Safari playback used direct video/audio
  with a container remux; strict Direct Play remains client/container
  dependent (Big Buck Bunny Direct Play was verified earlier).

All requirements of M5 are satisfied: per-request VF/VOSTFR selection,
1080p profile rules, French subtitle handling and representative playback.
No 4K, MULTi.VO or separate subtitle-account providers are configured.

## Jellyfin theme (Abyss)

Jellyfin's web client uses the pinned [Abyss theme](https://github.com/AumGupta/abyss-jellyfin),
configured in `hosts/homelab-pi/jellyfin-abyss.nix`; see
[ADR 0007](decisions/0007-jellyfin-abyss-theme.md). The upstream shell
installer is not used.

- Theme source is pinned to commit
  `bd6362a08a4a67c07cee1c2de91764549fc12d28` (post-`v1.2.3`, containing
  Jellyfin 12 fixes), fetched with `fetchFromGitHub`.
- `jellyfin-web-abyss` copies the nixpkgs web client, adds `abyss/abyss.css`
  and the Spotlight files under `ui/`, and injects the Spotlight loader script
  before `</body>` in `index.html`. A `jellyfin-abyss` wrapper reuses the
  cached Jellyfin server and changes only the launcher's `--webdir` path.
- Nixflix branding sets Custom CSS to
  `@import url('/web/abyss/abyss.css');` (with the base URL prefix when one is
  configured).
- `jellyfin-abyss-preferences.service` reconciles the `admin` display
  preferences for the `emby` client through the API using the existing
  encrypted API key credential. It is a oneshot before `jellyfin-ready.target`
  and is idempotent. It sets dark client/dashboard themes, the home order
  Continue Watching, Next Up, My Media, Recently Added, and backdrops on.

Upstream tests Jellyfin 12.1.x and 10.11.x; nixpkgs pins 12.4, so browser
verification remains required after deployment. The theme and Spotlight are
web-client features; the desktop/TV clients are not targeted. Browsers still
fetch Google Sans, Material Icons and Spotlight's update check from external
providers. After activation, hard-refresh the browser to clear cached CSS and
scripts. A Jellyfin web layout change may require updating the pinned theme or
the injection; the build fails loudly if `</body>` is no longer present.

The packages evaluate and build for `aarch64-linux` through the Linux builder.
The theme is active and booted on the Pi as generation 13; see
[Abyss theme verification](#abyss-theme-verification-2026-12-26). The operator
confirmed the visual rendering after a hard refresh.

## Abyss theme verification (2026-12-26)

`homelab-pi-media` was activated as generation 13 from commit `1b83b0c` with
`nixos-rebuild switch` over Access SSH. The active system and system profile are
`/nix/store/5836asf4xmbzdkypxpcsracnb16if31p-nixos-system-homelab-pi-26.11.20261223.a70507a`.
Generation 12
(`/nix/store/an3vpgy645n07bzba81x55q9qq3m5pmh-nixos-system-homelab-pi-26.11.20261223.a70507a`)
remains the rollback generation. The running system was still generation 12
until the Pi was rebooted on 2026-12-26; since that reboot the booted and
active systems are both generation 13, with zero failed units, all readiness
targets active, `jellyfin-branding.service` and
`jellyfin-abyss-preferences.service` successful, the patched webdir in use, and
the Abyss assets returning HTTP 200 on loopback and over WARP. All readiness
targets (`jellyfin`, `radarr`, `sonarr`, `prowlarr`, `qbittorrent`, `seerr`,
`recyclarr`), `cloudflared-homelab-pi.service`, `sshd.service` and
`bazarr.service` were active.

- The live Jellyfin process uses
  `--webdir=/nix/store/4cx7ybnm8qmsc5x6dya6nn3szdh2psfi-jellyfin-web-abyss/share/jellyfin-web`.
- `/web/index.html` contains the injected Spotlight script tag,
  `/web/abyss/abyss.css` (72,897 bytes) returns HTTP 200, and the three
  `/web/ui/spotlight-*` files return HTTP 200 on loopback and over the private
  WARP route `10.201.0.2:8096`. The served loader matches the built asset
  (SHA-256 `aa0b2a36bfbe4357f38dd77de1fc45ae34e834b31060f6a572cda4da9c2ab074`).
- The branding API returns `@import url('/web/abyss/abyss.css');`.
- The `admin` display preferences for `emby` return `ShowBackdrop=true`,
  `appTheme=dark`, `dashboardTheme=dark`, homesections `resume`, `nextup`,
  `smalllibrarytiles`, `latestmedia`, and `none` for orders 4–9. The
  preferences service reports the settings are already configured on restart.
- The operator confirmed the browser rendering after a hard refresh was
  correct; no visual defects were reported.

## Private web route and local Jellyfin access

Since 2026-12-27 the dedicated WARP web address is **`10.201.0.2`**. Jellyfin
listens on `0.0.0.0:8096` and is reachable on `10.201.0.2:8096`; Seerr binds
`10.201.0.2:5055`. The former `10.201.0.3` address and its rules were removed.
The firewall accepts only loopback traffic to `10.201.0.2` TCP 8096 and 5055
(plus established replies) and drops remaining traffic to that address. SSH
remains on `10.201.0.1:22` only. The Cloudflare private route
`10.201.0.2/32` already carries both ports; the operator must remove the
obsolete `10.201.0.3/32` route and WARP split-tunnel entry from the Cloudflare
control plane; the operator removed that route on 2026-12-27. See
[ADR 0009](decisions/0009-local-jellyfin-and-web-address.md).

For Chromecast and direct local playback, `end0` allows TCP 8096 only to
Jellyfin (`192.168.0.59:8096`), with application authentication still
required. No UDP 7359 discovery or mDNS/Avahi is declared: Chromecast uses
hard-coded DNS and cannot resolve `.local` names, so local URLs use the
LAN IP and the router should keep a DHCP reservation for `192.168.0.59`.
AirPlay from an iPhone/Mac to a TV only needs the sender to reach Jellyfin
over the LAN. Seerr stays WARP-only.

Verified on 2026-12-27 as generation 23
(`/nix/store/k462lvzsv77w9k4jb3ryb0ck69119904-nixos-system-homelab-pi-26.11.20261223.a70507a`):
`ss` showed `0.0.0.0:8096` and `10.201.0.2:5055`, the `.3` address no longer
answers, Seerr's Jellyfin hostname updated to `127.0.0.1:8096`, and all
readiness targets and services were active with no failed units.

- Local LAN: `http://192.168.0.59:8096` returned HTTP 200; TCP 5055 and 22 on
  `192.168.0.59` timed out.
- WARP: `http://10.201.0.2:8096` and `http://10.201.0.2:5055` returned HTTP
  200; TCP 22 on `10.201.0.2` timed out. The operator confirmed the three URLs
  and Access SSH over WARP, LAN port 22 blocked, and `192.168.0.59:5055`
  unreachable (timeout).
- Generation 23 is active and booted after a reboot on 2026-12-27; the reboot
  brought up `/srv/homelab-media` from `/dev/sda1` (`rw,noatime`) and all
  readiness targets, services, Seerr and the connector active with no failed
  units. Local and WARP endpoints still returned HTTP 200. Generation 21
  remains the SD-only rollback configuration.

## Encrypted credentials

`secrets/media-stack.json` contains the generated credentials for Radarr,
Sonarr, Prowlarr, Seerr and qBittorrent client authentication, encrypted with
sops and age to the Pi's existing recipient; `secrets/bazarr-api.json` holds the
declared Bazarr API key. `secrets/jellyfin.json` continues to hold the Jellyfin
API key and admin password. As with the other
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
M6 adds an automated encrypted Restic backup of both state directories to
Cloudflare R2 with a short local consistent snapshot; see
[observability and backups](observability-and-backups.md). The existing manual
local snapshot script remains available for ad-hoc backups: it stops the media
application services, streams both state directories as a consistent snapshot
and encrypts the stream to the Pi age recipient before restarting the services:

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

Restart Bazarr and the `jellyfin-ready`, `radarr-ready`, `sonarr-ready`,
`prowlarr-ready`, `qbittorrent-ready`, `seerr-ready` and `recyclarr-ready`
targets after extraction, then check failed units, readiness targets, library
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

## Verified on Pi (2026-12-26)

`homelab-pi-media` was built from the pinned flake, copied across Access SSH
and activated through a detached transient unit because it replaces the
connector with `cloudflared-homelab-pi`. The active and boot system paths are
`/nix/store/an3vpgy645n07bzba81x55q9qq3m5pmh-nixos-system-homelab-pi-26.11.20261223.a70507a`.
The new connector is active, the legacy `cloudflared-ssh` unit is inactive, all
readiness targets are active and systemd reported zero failed units.

- Service users and groups match the declared layout: Radarr, Sonarr,
  Jellyfin and qBittorrent use `media`; Bazarr keeps its own group and is a
  member of `media`; Prowlarr, Seerr and Recyclarr keep separate groups. The
  media roots are `root:media` with group write and setgid, both `.ignore`
  placeholders exist, and the library and download roots report the same
  filesystem device so hardlinks work. Application state directories belong
  to their service users.
- Prowlarr exposes exactly the reviewed `Homelab Big Buck Bunny` indexer, two
  applications (Radarr and Sonarr) and one qBittorrent download client. Radarr
  and Sonarr each have their expected root folder and one qBittorrent client;
  Radarr has one Torznab indexer from Prowlarr, Sonarr has none for the
  movie-only source. Seerr has one Jellyfin connection and one Radarr and
  Sonarr connection, using `Any` until M5 profiles. Recyclarr synced the
  custom formats and baseline profiles for both Arr services. Bazarr listens
  on `127.0.0.1:6767` and connected its Radarr and Sonarr SignalR feeds.
- An approved Seerr request for TMDB `10378` (request `2`) was added to Radarr
  at 15:57:28Z, grabbed at 16:00:38Z, downloaded by qBittorrent into
  `/srv/homelab-media/downloads/torrent/radarr/satplus-big-buck-bunny-2008`
  and imported by Radarr at 16:02:11Z to
  `/srv/homelab-media/library/movies/Big Buck Bunny (2008) [tmdbid-10378]/Big Buck Bunny (2008) - [WEBDL-480p][AAC 2.0][h264].mp4`.
  The import is a hardlink to the download (inode link count 2), size
  59,960,101 bytes, SHA-256
  `d12748db92b2b443ca514672108ad9899d19ff08b25160c7ea183bf11096eed8`.
  Jellyfin's `LibraryMonitor` refreshed the `movies` library automatically at
  16:03:13Z, created item `4165cbb8a7b537fc43d10dddaa2e765c` at 16:03:20Z
  without manual UI action, and its static stream returned the same SHA-256.
- Measured with the stack running and during the download, memory was
  1.6–1.7 GiB used of 3.7 GiB (2.0–2.1 GiB available), SD storage was
  7.1–7.2 GiB used of 30 GiB (21 GiB available) and no swap was in use. No
  additional mounts, swap or tuning were declared for this workload; the USB
  media candidate was unmounted pending SMART verification at that time (it
  was validated and migrated on 2026-12-27; see the migration results above).
- The encrypted state backup was tested twice. It produced a 100 MB
  age-encrypted archive containing both `/var/lib/homelab-media` and
  `/var/lib/recyclarr`, decrypted to the expected path list without any
  secret paths, and restarted the services with all readiness targets active
  and zero failed units.
