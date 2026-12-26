# 0008: Language profiles for VOSTFR and VF requests

- Status: Accepted
- Date: 2026-12-26

## Context

The operator watches movies and series in VOSTFR (original audio with French
subtitles) and VF, with VOSTFR as the preferred default. When VF is requested,
the French dub from France (VFF) is preferred over the Quebec dub (VFQ), with
VF2 (both dubs in one release) accepted as an alternative. The target quality is
1080p to keep Direct Play practical on the Raspberry Pi 4, and there is a single
Seerr user.

Seerr does not provide a reliable native per-request language selector, and
Sonarr v4 removed the former language profiles. Languages are therefore
expressed with quality profiles and custom formats, and Seerr routes a request
to a quality profile. TRaSH Guides maintain French quality profiles and custom
formats for VOSTFR, MULTi.VF and MULTi.VO, including scores for VFF, VFQ and
VF2. Radarr also stores a profile language and uses release-language metadata.

The acquisition sources are the authorized public and free indexers configured
in `hosts/homelab-pi/public-indexers.nix`; only 1080p is in scope.

## Decision

Keep two explicit 1080p quality profiles in both Radarr and Sonarr, synchronized
by Recyclarr from the guide-backed TRaSH French definitions:

- `VOSTFR 1080p` (Radarr trash ID `1addc08c4232bc2617684d517df15f75`, Sonarr
  `b34c968f58433a38e0e690d42a1dc37e`), set as the default profile on the Seerr
  Radarr and Sonarr servers;
- `VF 1080p` (Radarr `500ecc23572575511fd81893777d1e06`, Sonarr
  `58e8dc75731040612dd6f4ac0676bfd7`), selectable per request through Seerr's
  Advanced Options for the administrator, with VFF and VF2 custom formats scored
  at 101 while VFQ remains at the guide default of 0.

Keep a single Seerr server entry per Arr application and rely on per-request
profile selection instead of defining duplicate server entries. Reset
unmatched scores on both profiles and restore the TRaSH quality definition
(`movie` for Radarr, `series` for Sonarr), dropping the M4 sample-size override.
MULTi.VO and a separate MULTi choice are not exposed, and 4K is out of scope.

Subtitle fulfillment for VOSTFR and French preferences in Jellyfin/Bazarr is a
companion part of milestone M5 and is documented in the media stack guide.

## Consequences

- Seerr keeps VOSTFR as the default request path; choosing VF requires the
  per-request profile selector rather than the main request button. The single
  administrator has the required Seerr permissions.
- The profile choice is fixed on a request once submitted; changing language
  for existing media is a manual profile change and re-search.
- VFF/VFQ detection depends on release titles and language metadata reported by
  indexers. Not every public indexer reports these labels, so an unexpected dub
  variant can still be selected; TRaSH scores are balanced to avoid download
  loops.
- Recyclarr pulls the TRaSH guide definitions at each sync, so guide updates
  can adjust scores or qualities; changes are reviewed through Recyclarr logs
  and validation.
- Built-in and previous profiles (including `Any` and the M4 SQP baseline)
  remain present in the Arr applications but are not used by Seerr as defaults.
- VOSTFR releases without embedded French subtitles depend on Bazarr, and VF
  releases with foreign-language passages may need forced subtitles; both are
  handled in the subtitle part of M5.
