# 0005: Boundary for the AI media assistant

- Status: Superseded by [0010](0010-no-ai-media-assistant.md)
- Date: 2026-12-25

## Context

A later milestone will add a conversational media assistant for discovery, requests, language and quality selection, subtitles and status checks. It must not become an administrative backdoor into the homelab.

## Decision

Keep the media assistant logically and privilege-wise separate from infrastructure automation.

- It runs as an unprivileged service or isolated workload, separate from root-owned host automation.
- It uses only narrowly scoped tools or APIs for media discovery, Jellyfin libraries and history, media requests, language/quality profiles, subtitles and request status.
- It has no root access, no unrestricted shell and no access to infrastructure secrets or Cloudflare credentials.
- Infrastructure changes remain in Nix and human-approved deployment workflows.
- Before implementation, evaluate official Codex integrations (SDK, CLI, MCP and other supported interfaces), authentication methods, subscription limits, unattended execution and ARM64 compatibility.

## Consequences

- Media operations must expose explicit, auditable tool boundaries; direct database or filesystem access is not a shortcut.
- The assistant can be developed and tested without granting it host privileges.
- Authentication and authorization for the assistant remain separate from the homelab's system management credentials.
