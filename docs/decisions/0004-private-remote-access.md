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
- Use a dedicated tunnel on the Pi for web access. The four existing server connectors run on external VPSs, with no established route to the Pi's LAN. The new tunnel is remotely managed in the existing organisation.
- Use a separate tunnel named `Homelab Pi` on the Pi for Access for Infrastructure, with its own credential, target and policy. The name identifies the machine managed through the tunnel. Create it when SSH integration begins. This keeps administrative routing out of the web tunnel and lets either credential be rotated independently.
- Audit existing routes and tunnels before adding anything; avoid CIDR overlap and document Cloudflare-side changes.
- WARP enrollment, identity and device revocation are part of the security boundary. Keep application authentication enabled and use Gateway or Access policies where they add value.
- Use Access for Infrastructure for privileged SSH and supported infrastructure targets. Administrators connect through the Cloudflare One Client; Access policies use the existing identity provider, with MFA and device posture where available. The target trusts the Cloudflare SSH CA and issues short-lived certificates, with audit logging.
- The installed system accepts SSH only via Access for Infrastructure. The SD-card provisioning image retains the temporary LAN key to bootstrap an empty card and restore the host identity over SSH to the Pi's current LAN address.
- Physical recovery uses a local boot rollback or a fresh provisioning image and restoration of the host identity. A dedicated LAN recovery key is unnecessary for this design. The physical recovery procedure still needs a live test.
- No inbound ports or public hostnames are opened by default.
- Resolve the address model during host setup: a CIDR route requires a private listening address or local reverse proxy; hostname routing may allow loopback-only services if the required Cloudflare features are available.
- For Jellyfin, direct LAN playback remains preferred. Cloudflare documents private network routes as suitable for high-traffic media servers; measure remote throughput through the private path rather than assuming a restriction.

Cloudflare-side configuration is external to Nix. It is documented in the repository; Terraform/OpenTofu may be introduced later only if justified.

## M3 rollout

The reported WARP profile uses Exclude mode. Its exclusions cover the Pi's last
known LAN address and allow the four existing server routes through WARP. Begin
with an empty web tunnel named `Homelab Pi Web`. Install the connector through
NixOS after encrypting its tunnel token with the Pi's age recipient. The pinned
NixOS module takes a locally managed JSON credential. For this remotely managed
tunnel, use the pinned native `cloudflared` package with a systemd credential
and `tunnel run --token-file`.

Before adding a route, verify private hostname resolution, the Gateway proxy
and the IP range used for initial hostname resolution on the enrolled test
device. Prefer an exact hostname for the first web test. Check client network
overlap before adding any IP route. The existing `10.200.0.x` addresses serve
professional infrastructure. For homelab SSH, use the exact target
`10.201.0.1/32` on `Homelab Pi` after checking for overlap. The Pi binds the address to loopback and accepts only loopback
SSH traffic to it. OpenSSH trusts the organisation's Access for Infrastructure
CA on this address and disables static key authentication and forwarding there.
The normal generation listens only on this address. Configure the Access
application for SSH on port 22, with the intended administrator identity and
Unix user `benjamin`.

## Jellyfin web pilot

The enrolled Mac's WARP profile forwards the `internal` suffix to its
local DNS resolver. To keep the shared DNS profile intact, the pilot uses
a dedicated `10.201.0.2/32` route on `Homelab Pi Web`. The operator
checked that no existing route or split-tunnel exclusion covers this IP.
The pilot binds `10.201.0.2` to loopback and uses firewall rules limiting
traffic to the local Jellyfin HTTP service on TCP 8096. The existing
Access infrastructure IP remains dedicated to SSH. The route was added to `Homelab Pi Web` in the default virtual network.
The enrolled Mac retrieved Jellyfin's server information, authenticated and
played the approved sample over WARP. A connection to TCP 22 on the web
address timed out. Jellyfin reported Direct Play for Safari. A complete
59,960,101-byte original stream from the Mac over WARP returned HTTP 200 in
35.375 seconds, averaging 13.6 Mbit/s. Use the private web route for remote
Direct Play with the tested H.264/AAC profile. Prefer LAN playback when
available. This single-client result does not establish capacity for higher
bitrates, concurrent streams or other clients.

## Consequences

- No public attack surface is created for private services, and access is tied to enrolled devices.
- The homelab depends on an external control plane and connector; the connector and credentials must be monitored and backed up/recoverable.
- SSH administration depends on Cloudflare Access and the configured identity provider. Recovery from an unavailable Access path requires physical access.
- Services reached through CIDR routes may need non-loopback bindings or a local reverse proxy, which changes Nixflix and firewall configuration; exact hostname routing reduces that exposure.
- Separate web and infrastructure connectors require two services and credentials to monitor.
- The tunnel is an outbound connection, so split-tunnel and DNS configuration on client devices must be maintained.
- Reusing an existing organisation reduces setup but shared profile changes require care.

## References

- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/private-net/>
- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/use-cases/ssh/ssh-infrastructure-access/>
- <https://developers.cloudflare.com/cloudflare-one/team-and-resources/devices/cloudflare-one-client/>
- <https://developers.cloudflare.com/fundamentals/reference/policies-compliances/delivering-videos-with-cloudflare/>
- <https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/private-net/cloudflared/connect-private-hostname/>
- <https://developers.cloudflare.com/tunnel/reference/run-parameters/>
