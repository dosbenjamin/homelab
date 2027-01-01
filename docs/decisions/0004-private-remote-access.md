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
- Use one remotely managed tunnel named `Homelab Pi` with a native connector on the Pi. Keep the web CIDR and the Access for Infrastructure SSH target on separate loopback addresses with separate access controls.
- The operator consolidated the former `Homelab Pi Web` and infrastructure routes onto `Homelab Pi`.
- Audit existing routes and tunnels before adding anything; avoid CIDR overlap and document Cloudflare-side changes.
- WARP enrollment, identity and device revocation are part of the security boundary. Keep application authentication enabled and use Gateway or Access policies where they add value.
- Use Access for Infrastructure for privileged SSH and supported infrastructure targets. Administrators connect through the Cloudflare One Client; Access policies use the existing identity provider, with MFA and device posture where available. The target trusts the Cloudflare SSH CA and issues short-lived certificates, with audit logging.
- The installed system accepts SSH only via Access for Infrastructure. The SD-card provisioning image retains the temporary LAN key to bootstrap an empty card and restore the host identity over SSH to the Pi's current LAN address.
- Physical recovery uses a local boot rollback or a fresh provisioning image and restoration of the host identity. A dedicated LAN recovery key is unnecessary for this design. The physical recovery procedure still needs a live test.
- No inbound ports or public hostnames are opened by default.
- Use a listening address the connector can reach for each CIDR route. On the Pi the connector reaches both dedicated addresses on loopback.
- For Jellyfin, direct LAN playback remains preferred. Cloudflare documents private network routes as suitable for high-traffic media servers; measure remote throughput through the private path rather than assuming a restriction.

Cloudflare-side configuration is external to Nix. It is documented in the repository; Terraform/OpenTofu may be introduced later only if justified.

## M3 rollout

The reported WARP profile uses Exclude mode. Its exclusions cover the Pi's last
known LAN address and allow the four existing server routes through WARP.
Install the `Homelab Pi` connector through NixOS after encrypting its
tunnel token with the Pi's age recipient. The pinned
NixOS module takes a locally managed JSON credential. For this remotely managed
tunnel, use the pinned native `cloudflared` package with a systemd credential
and `tunnel run --token-file`.

Before adding a route, verify private hostname resolution, the Gateway proxy
and the IP range used for initial hostname resolution on the enrolled test
device. Prefer an exact hostname for the first web test. Check client network
overlap with existing routes before adding any IP route. For homelab SSH,
use the exact target
`10.201.0.1/32` on `Homelab Pi` after checking for overlap. The Pi binds the address to loopback and accepts only loopback
SSH traffic to it. OpenSSH trusts the organisation's Access for Infrastructure
CA on this address and disables static key authentication and forwarding there.
The normal generation listens only on this address. Configure the Access
application for SSH on port 22, with the intended administrator identity and
Unix user `benjamin`.

## Jellyfin web pilot

The enrolled Mac's WARP profile forwards the `internal` suffix to its
local DNS resolver. To keep the shared DNS profile intact, the pilot uses
a dedicated `10.201.0.2/32` route. The operator confirmed that this route
and the `10.201.0.1/32` infrastructure target both use `Homelab Pi`, with
no broader homelab LAN route.
The pilot binds `10.201.0.2` to loopback and uses firewall rules limiting
traffic to the local Jellyfin HTTP service on TCP 8096. The existing
Access infrastructure IP remains dedicated to SSH.

The enrolled Mac retrieved Jellyfin's server information, authenticated and
played the approved sample over WARP. A connection to TCP 22 on the web
address timed out. Jellyfin reported Direct Play for Safari. A complete
59,960,101-byte original stream from the Mac over WARP returned HTTP 200 in
35.375 seconds, averaging 13.6 Mbit/s. Use the private web route for remote
Direct Play with the tested H.264/AAC profile. Prefer LAN playback when
available. This single-client result does not establish capacity for higher
bitrates, concurrent streams or other clients.

## Seerr web route (superseded 2026-12-27)

This section records the initial dedicated `10.201.0.3` Seerr route. On
2026-12-27 the web addresses were consolidated onto `10.201.0.2` (Jellyfin
8096, Seerr 5055) and Jellyfin gained scoped LAN access for Chromecast; see
[ADR 0009](0009-local-jellyfin-and-web-address.md) and the
[media stack reference](../media-stack.md#access-and-network).

Seerr uses the same dedicated-address pattern on the next free private address,
`10.201.0.3/32`, bound to loopback. The Pi firewall accepts only loopback
traffic to Seerr's TCP 5055 port on that address and drops the rest. The
matching private route belongs to `Homelab Pi` and is added to the WARP split
tunnel by the operator in the Cloudflare control plane. No broad LAN route is
added. The NixOS side lives in `hosts/homelab-pi/media.nix`.

Deployed on 2026-12-26 as generation 14
(`/nix/store/8c3mz4w63b52v97dcqyjlmgnm44jb55y-nixos-system-homelab-pi-26.11.20261223.a70507a`).
`seerr.service` listens only on `10.201.0.3:5055`, `127.0.0.1:5055` is closed,
and the firewall rules accept only loopback traffic to TCP 5055 on that
address. From the enrolled Mac with WARP, Seerr's public settings API returned
HTTP 200 over `10.201.0.3:5055`; TCP 22 and 8096 on `10.201.0.3` timed out,
while Jellyfin remained reachable on `10.201.0.2:8096`. Generation 13
(`/nix/store/5836asf4xmbzdkypxpcsracnb16if31p-nixos-system-homelab-pi-26.11.20261223.a70507a`)
remains the booted and rollback generation until a reboot. See the
[media verification runbook](../runbooks/media-verification.md#private-web-route-and-local-access-verification-2026-12-27).

## Consequences

- No public attack surface is created for private services, and access is tied to enrolled devices.
- The homelab depends on an external control plane and connector; the connector and credentials must be monitored and backed up/recoverable.
- SSH administration depends on Cloudflare Access and the configured identity provider. Recovery from an unavailable Access path requires physical access.
- Each CIDR route exposes one destination address to enrolled clients. The Pi firewall limits which listeners on that address are reachable through the local connector.
- The web and SSH paths share connector availability and credential rotation. Local bindings, firewall rules and the Access infrastructure policy enforce the distinct service scopes.
- The tunnel is an outbound connection, so split-tunnel and DNS configuration on client devices must be maintained.
- Reusing an existing organisation reduces setup but shared profile changes require care.

## References

- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/private-net/>
- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/use-cases/ssh/ssh-infrastructure-access/>
- <https://developers.cloudflare.com/cloudflare-one/team-and-resources/devices/cloudflare-one-client/>
- <https://developers.cloudflare.com/fundamentals/reference/policies-compliances/delivering-videos-with-cloudflare/>
- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/private-net/cloudflared/connect-private-hostname/>
- <https://developers.cloudflare.com/tunnel/reference/run-parameters/>
