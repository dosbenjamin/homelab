# 0013: Relaxed French profiles and manual 4K profiles

- Status: Accepted
- Date: 2026-12-27

## Context

French VF releases are rarer on the authorized public indexers than English
or VOSTFR releases. The original `VF 1080p` and `VOSTFR 1080p` profiles only
accepted 1080p qualities with strict size thresholds and had no fallback for
lower resolutions or 4K. The operator prefers VF but wants VOSTFR to remain
the Seerr default, wants more flexible profiles, accepts manual fallback to
VOSTFR, and wants 4K only through separate profiles selected manually.

## Decision

- Keep `VOSTFR 1080p` as the default Seerr profile.
- Relax `VOSTFR 1080p` and `VF 1080p` for Radarr:
  - keep the 1080p group first;
  - allow `Bluray-720p` and the `WEB 720p` group (`WEBDL-720p`/`WEBRip-720p`)
    as lower-priority fallbacks;
  - lower minimum movie sizes to 15 MB/min for `Bluray-1080p`, 5 MB/min for
    1080p WEB, 8 MB/min for `Bluray-720p`, and 3 MB/min for 720p WEB.
  - keep the language rules strict: VOSTFR remains original-language oriented
    and VF requires French.
- Add the official TRaSH French UHD templates as separate manual profiles:
  - Radarr `VOSTFR 4K` (`525bf0513e2ac22fe116e8d7bec0a6b5`) and `VF 4K`
    (`e64b266178c7f70e208f493f00e0e50a`);
  - Sonarr `VOSTFR 4K` (`d6252dce6af535107ed4b03e68052ae8`) and `VF 4K`
    (`68c8b82ad2b7ea1941fce71eb56421c3`).
  Restrict the allowed qualities to the `Bluray|WEB 2160p` group so selecting
  a 4K profile targets 2160p only. Keep VFF/VF2 score 101 on `VF 4K`.
- Do not create a separate 2K/1440p profile: Radarr/Sonarr do not expose a
  standard 1440p quality tier and such release names are ambiguous.
- Add `homelab-media-diagnose movie|series <id|title>` on the Pi (run with
  sudo) to list release search results, rejection reasons and French/multi
  candidates.
- Add French-friendly indexers only after the operator explicitly approves
  each named source. The Prowlarr EZTV definition error remains a separate
  unresolved follow-up.

## Consequences

- More releases qualify, including smaller/720p files and manual 4K fallback
  choices. The default Seerr request still selects `VOSTFR 1080p`.
- 4K profiles are never chosen automatically; files can be 15–60 GB and the
  Pi cannot transcode 4K, so playback depends on the client and network.
- Lower size thresholds may accept lower-bitrate files; language and quality
  safeguards remain in place.
- Official French 4K templates are synced by Recyclarr and create/update
  profiles 10 (`VOSTFR 4K`) and 11 (`VF 4K`) in Radarr and Sonarr.
- French indexer availability is still the main constraint; profile changes
  alone cannot create VF releases that are absent from the indexers. After
  explicit authorization, the public French indexer `World-torrent` was added
  and synced to Radarr and Sonarr; private French indexers remain unauthorised.
