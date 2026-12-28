# 0014: Deterministic Telegram media request bot

- Status: Accepted
- Date: 2026-12-27
- Supersedes: [0010](0010-no-ai-media-assistant.md)

## Context

ADR 0010 declined an AI media assistant because Seerr already handled
discovery and requests and an LLM added cost, credentials and prompt-injection
risk for little gain. Since then, experience with localized French titles
showed a remaining gap: Radarr searches `Frozen II` and
`La Reine des neiges II 2019`, while the authorized indexer World-torrent
answers `Reine des neiges 2` and does not return the release for Radarr's
query. A manual grab was needed.

The operator wants a Telegram interface for requests and status without
opening Seerr, while keeping Seerr as the official request tracker and
keeping all operations deterministic and bounded.

## Decision

Build a **deterministic Telegram media bot** without any LLM or model
credentials:

- Dedicated bot and `secrets/media-bot.json` with `bot-token` and `chat-id`;
  only the configured chat ID is accepted. Commands and replies are English.
- Native systemd service on the Pi, Python standard library only, DynamicUser,
  outbound Telegram long polling (no inbound port or Cloudflare change), API
  keys injected through a root-only sops-rendered environment file, no shell
  and no root automation access.
- `/request <title> [profile] [seasons]`: search Seerr/TMDB, rank localized
  matches, let the user choose the result and profile (default `VOSTFR 1080p`),
  preselect missing series seasons with multi-select toggles/`All missing`, and
  create the official request through the Seerr API after confirmation.
- `/status [title]`: report Seerr request/media status, Radarr/Sonarr library
  state, Arr queue and qBittorrent progress.
- `/cancel <title>`: cancel an active Seerr request after explicit inline
  confirmation. It matches the request's Radarr/Sonarr item and related
  qBittorrent torrents (Arr queue, pending bot grabs and normalized title/year
  within the expected category), deletes incomplete torrents with their files,
  removes Arr queue entries, deletes the Radarr movie or Sonarr series, or
  unmonitors cancelled series seasons when other requests or imported seasons
  remain, then deletes the Seerr request and its now-unused media record.
  Requests with imported files or Seerr availability are refused so library
  media is never deleted. No-argument `/cancel` still aborts the current
  pending interactive action.
- `/find <title> [profile] [season]`: localized Prowlarr fallback search using
  title variants from Radarr/Sonarr metadata, Roman/Arabic numeral conversion,
  with/without-year variants and strict matching against the target title.
  It requires an existing Seerr request created with `/request` first (and,
  for series, a requested season); manual grabs are also rejected if that
  Seerr request no longer exists.
  Results are labelled `MATCHES PROFILE`, `PROFILE RELAXED` or
  `BYPASS REQUIRED` with explicit reasons (language, quality/fallback, FR LQ
  group, size, seeders, ambiguous MULTI, codec).
- Manual grabs require an explicit confirmation; a `BYPASS REQUIRED` release
  requires a second explicit confirmation. qBittorrent receives the release in
  the `radarr`/`sonarr` category so Radarr/Sonarr can import it and update
  Seerr/Jellyfin; the bot tracks the grab and reports completion/import.
- Series `/find` is limited to season-level search (a season number is
  required) with pack/season matching.
- No AI/LLM, no MCP server, no arbitrary shell commands, no model provider
  dependency. Infrastructure changes remain Nix-only and human-approved.

## Consequences

- Seerr remains the single source of truth for requests; the bot uses its
  official API and never replaces it.
- The bot can find and offer localized releases Radarr misses without hiding
  profile violations. Bypassing the profile is always explicit and audited.
- Manual grabs can temporarily bypass profile quality safeguards (e.g. FR LQ
  groups such as EXTREME or 720p fallback); the user sees the reasons first.
- Request cancellation never removes imported library media: `/cancel <title>`
  refuses available titles and shows the exact torrents, queue entries and Arr
  changes before confirmation.
- Bot availability does not affect the media stack if the service stops; its
  pending interactive actions live in memory and expire, while confirmed grab
  tracking persists under `/var/lib/homelab-media-bot`.
- Telegram messages contain technical media titles/status, never credentials;
  the allowlisted chat ID remains the access boundary.
