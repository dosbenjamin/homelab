# 0009: Local Jellyfin access for Chromecast and consolidated web address

- Status: Accepted
- Date: 2026-12-27

## Context

Jellyfin is the only media service that streams video. Chromecast receivers
cannot join WARP and use hard-coded Google DNS servers, so they can neither
reach the private `10.201.0.2` route nor resolve `.local` mDNS names. AirPlay
from an Apple device to a TV is different: the sender fetches from Jellyfin
and forwards to the TV, so it only needs LAN reachability from the sender.

Seerr has no video stream and can remain available only through the private
WARP route. The homelab had two dedicated WARP private addresses,
`10.201.0.2` (Jellyfin) and `10.201.0.3` (Seerr). Cloudflare private routes
operate per IP range, so using two addresses adds a route and split-tunnel
entry without adding meaningful isolation once the Pi firewall already limits
loopback traffic by port. The LAN address `192.168.0.59` comes from DHCP and
can change unless reserved.

## Decision

- Keep one dedicated WARP web address, `10.201.0.2`, for both services:
  Jellyfin on TCP 8096 and Seerr on TCP 5055. Remove `10.201.0.3` and its
  Cloudflare route/WARP split-tunnel entry. SSH keeps its dedicated
  `10.201.0.1` target.
- Bind Jellyfin to all IPv4 interfaces (`localNetworkAddresses = []`). Allow
  only TCP 8096 to Jellyfin on the local Ethernet interface `end0`, with
  Jellyfin authentication still enforced. Do not add UDP 7359 discovery, mDNS
  or Avahi; use the DHCP-reserved LAN IP `192.168.0.59:8096` for Chromecast
  and local access.
- Keep Seerr bound to `10.201.0.2:5055` on loopback only, never on `end0`.
- Keep the firewall drop and port-scoped accept rules for `10.201.0.2`
  loopback traffic; Jellyfin LAN access is limited to TCP 8096.

The operator manages the Cloudflare-side route removal and the router DHCP
reservation externally.

## Consequences

- Chromecast can fetch media from Jellyfin directly on the LAN using
  `http://192.168.0.59:8096`; casting devices must use the LAN URL rather
  than the WARP URL when starting a cast.
- LAN clients can reach the Jellyfin login/API over plain HTTP. The LAN is
  less controlled than WARP enrollment; this is accepted for local playback,
  with only port 8096 exposed and application authentication retained.
  Restricting the firewall source to reserved Chromecast/administration IPs
  remains a possible hardening step.
- If the DHCP reservation changes or is absent, casting URLs must be updated.
- WARP URLs simplify to `http://10.201.0.2:8096` (Jellyfin) and
  `http://10.201.0.2:5055` (Seerr); one Cloudflare route covers both.
- The SD-only `homelab-pi-media` output remains the rollback configuration;
  deployments after this decision target `homelab-pi-jellyfin-usb`.
