# 0004: Private remote access with Cloudflare Zero Trust

- Status: Accepted
- Date: 2026-12-25

## Context

Remote access should not require exposing services to the public Internet. An existing Cloudflare Zero Trust organisation, private resources and tunnels are already in use. On client devices, WARP (Cloudflare One Client) connects to the organisation to reach private resources.

Cloudflare's terms distinguish public proxying/CDN delivery from private Zero Trust access, but high-volume video through Cloudflare remains a grey area. The homelab also runs on a home network without assuming a publicly routable IPv4 address.

## Decision

Use private-by-default remote access through the existing Cloudflare Zero Trust organisation.

- Reuse the existing organisation and enrolled device identities; do not create a parallel VPN system by default.
- Run `cloudflared` on a homelab host (or a host that can reach the homelab network) and publish private routes to the homelab CIDR or private hostnames.
- Prefer a dedicated homelab tunnel in the existing organisation. Reuse an existing tunnel only if it already runs on the homelab host and can reach the required network.
- Audit existing routes and tunnels before adding anything; avoid CIDR overlap and document Cloudflare-side changes.
- WARP enrollment, identity and device revocation are part of the security boundary. Keep application authentication enabled and use Gateway or Access policies where they add value.
- No inbound ports or public hostnames are opened by default.
- Resolve the address model during host setup: a CIDR route requires a private listening address or local reverse proxy; hostname routing may allow loopback-only services if the required Cloudflare features are available.
- For Jellyfin, prefer direct LAN playback. Treat remote video through the private tunnel as a measured choice; if it is unsuitable, use a separate compliant path rather than opening an arbitrary public port.

Cloudflare-side configuration is external to Nix. It is documented in the repository; Terraform/OpenTofu may be introduced later only if justified.

## Consequences

- No public attack surface is created for private services, and access is tied to enrolled devices.
- The homelab depends on an external control plane and connector; the connector and credentials must be monitored and backed up/recoverable.
- Services reachable through CIDR routes may need non-loopback bindings, which changes Nixflix and firewall configuration.
- The tunnel is an outbound connection, so split-tunnel and DNS configuration on client devices must be maintained.
- Reusing an existing organisation reduces setup but shared profile changes require care.
