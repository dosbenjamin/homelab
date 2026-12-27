# 0010: No AI media assistant

- Status: Superseded by [0014](0014-deterministic-telegram-media-bot.md)
- Date: 2026-12-27

## Context

Milestone M6 and ADR 0005 planned an unprivileged AI media assistant for
discovery, requests, language and quality selection, subtitles and status
checks. That need was defined before Seerr was deployed and understood.

Seerr now handles discovery and film/series requests, and M5 resolved
per-request VF/VOSTFR selection through Radarr/Sonarr quality profiles (ADR
0008). On desktop, requests go directly through Seerr; on mobile, Streamyfin
and the mobile web version of Seerr provide the same request path over WARP.

An assistant would add an external interface, model credentials and
subscription or API cost, a prompt-injection surface and another service to
maintain for little added capability over Seerr.

## Decision

Do not build the AI media assistant. Remove M6 from the roadmap and supersede
ADR 0005. Media requests remain handled by Seerr through the existing private
access paths.

## Consequences

- No assistant service, MCP server, chat bot or model credentials are added to
  the homelab.
- Using coding agents to maintain this repository is a development workflow and
  is unrelated to hosting an AI service on the Pi.
- Seerr remains the single request entry point, with language selection
  following ADR 0008.
