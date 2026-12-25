# 0004: Private remote access with Cloudflare Zero Trust

- Status: Accepted
- Date: 2026-12-25

## Context

Remote access should not require exposing services to the public Internet. An existing Cloudflare Zero Trust organisation, private resources and tunnels are already in use. On client devices, WARP (Cloudflare One Client) connects to the organisation to reach private resources.

Cloudflare Access for Infrastructure is also adopted for privileged SSH and supported infrastructure administration. It uses the Cloudflare One Client, identity-aware Access policies and short-lived SSH certificates instead of long-lived user SSH keys. Cloudflare Tunnel private network routes are reserved for web panels and pages, not broad LAN access or generic SSH access. Cloudflare documents that Access for Infrastructure itself uses the Cloudflare One Client and a Cloudflare Tunnel connector on the server.

Cloudflare documents that its restriction on delivering video with Cloudflare does not apply to private network routes, which may be used for high-traffic workloads such as media servers. Direct LAN playback remains preferred, and remote throughput should still be measured. The homelab also runs on a home network without assuming a publicly routable IPv4 address.

## Decision

Use private-by-default remote access through the existing Cloudflare Zero Trust organisation.

- Reuse the existing organisation and enrolled device identities; do not create a parallel VPN system by default.
- Run `cloudflared` on a homelab host and expose only the web panels and pages through narrowly scoped private routes. Prefer exact private hostnames; do not publish a broad LAN CIDR route by default.
- Keep SSH out of generic tunnel private-network routes. Access for Infrastructure uses separate infrastructure targets and policies. Because upstream documents that it also requires a Cloudflare Tunnel connector on the server, M3 decides whether to use a separate connector or share a connector while keeping web routes and infrastructure targets/policies distinct.
- Prefer a dedicated homelab tunnel in the existing organisation. Reuse an existing tunnel only if it already runs on the homelab host and can reach the required network.
- Audit existing routes and tunnels before adding anything; avoid CIDR overlap and document Cloudflare-side changes.
- WARP enrollment, identity and device revocation are part of the security boundary. Keep application authentication enabled and use Gateway or Access policies where they add value.
- Use Access for Infrastructure for privileged SSH and supported infrastructure targets. Administrators connect through the Cloudflare One Client; Access policies use the existing identity provider, with MFA and device posture where available. The target trusts the Cloudflare SSH CA and issues short-lived certificates, with audit logging.
- Temporary key-based SSH for initial provisioning is restricted to the private LAN and disabled or removed once Access for Infrastructure is verified.
- Define and test a break-glass administration path before relying solely on Access for Infrastructure. It must remain non-public; the exact mechanism is selected during M3.
- No inbound ports or public hostnames are opened by default.
- Resolve the address model during host setup: a CIDR route requires a private listening address or local reverse proxy; hostname routing may allow loopback-only services if the required Cloudflare features are available.
- For Jellyfin, direct LAN playback remains preferred. Cloudflare documents private network routes as suitable for high-traffic media servers; measure remote throughput through the private path rather than assuming a restriction.

Cloudflare-side configuration is external to Nix. It is documented in the repository; Terraform/OpenTofu may be introduced later only if justified.

## Consequences

- No public attack surface is created for private services, and access is tied to enrolled devices.
- The homelab depends on an external control plane and connector; the connector and credentials must be monitored and backed up/recoverable.
- SSH administration now depends on Cloudflare Access and the configured identity provider; the break-glass path and recovery documentation are mandatory, not optional.
- Services reached through CIDR routes may need non-loopback bindings or a local reverse proxy, which changes Nixflix and firewall configuration; exact hostname routing reduces that exposure.
- Keeping the web tunnel limited to web panels and pages may require a separate `cloudflared` connector for Access for Infrastructure targets, with its own credentials and monitoring.
- The tunnel is an outbound connection, so split-tunnel and DNS configuration on client devices must be maintained.
- Reusing an existing organisation reduces setup but shared profile changes require care.

## References

- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/private-net/>
- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/use-cases/ssh/ssh-infrastructure-access/>
- <https://developers.cloudflare.com/cloudflare-one/team-and-resources/devices/cloudflare-one-client/>
- <https://developers.cloudflare.com/fundamentals/reference/policies-compliances/delivering-videos-with-cloudflare/>
