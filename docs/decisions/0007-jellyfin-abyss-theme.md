# 0007: Jellyfin Abyss theme integration

- Status: Accepted
- Date: 2026-12-26

## Context

Jellyfin's web interface can be customised with server-side Custom CSS, and the
Abyss theme additionally installs a Spotlight home banner by adding files and a
script tag to `jellyfin-web`. Upstream distributes an interactive installer
that writes into the Jellyfin web directory and calls Jellyfin's administrative
API after prompting for an admin password.

On NixOS, `jellyfin-web` lives read-only in `/nix/store` and is replaced by
rebuilds, so the upstream installer cannot provide a durable configuration.
The homelab also requires pinned sources, declarative configuration and
idempotent reconciliation without interactive credentials or plaintext
passwords.

## Decision

Package and configure Abyss declaratively in
`hosts/homelab-pi/jellyfin-abyss.nix`:

- Fetch `AumGupta/abyss-jellyfin` from a pinned revision
  `bd6362a08a4a67c07cee1c2de91764549fc12d28` (2026-12-20), after the latest
  release `v1.2.3`, because the unreleased commits contain fixes for
  Jellyfin 12. The source is MIT-licensed and its Nix hash is pinned.
- Build `jellyfin-web-abyss` from the pinned nixpkgs `jellyfin-web`: copy the
  web client, add `abyss/abyss.css` and the Spotlight files under `ui/`, and
  inject `<script src="ui/spotlight-loader.js" data-abyss-spotlight></script>`
  before `</body>` in `index.html`. The build fails if `</body>` is absent.
- Expose the patched web client through a `jellyfin-abyss` wrapper that
  symlinks the cached `jellyfin` server output and rewrites only the `--webdir`
  path in its generated launcher. Changing the theme therefore does not rebuild
  the .NET server.
- Use Nixflix's `nixflix.jellyfin.branding.customCss` to import the locally
  served `/web/abyss/abyss.css` (base-path aware).
- Use a repository-owned oneshot service,
  `jellyfin-abyss-preferences.service`, to reconcile the admin display
  preferences through the Jellyfin API. It authenticates with the existing
  encrypted Jellyfin API key, runs after user and API readiness and before
  `jellyfin-ready.target`, and writes only when values differ. It sets dark
  client/dashboard themes, the recommended home section order and backdrops.

The upstream installer is not run and the admin password is not used by the
configuration service.

## Consequences

- Rebuilds and new generations recreate the theme and Spotlight files from the
  pinned source; no manual step is needed after a Jellyfin rebuild.
- Updating the theme is a deliberate revision and hash change. Upstream states
  that Jellyfin updates may require theme updates; Jellyfin's pinned version is
  12.4, while upstream lists 12.1.x as tested.
- The build assumption about `</body>` and the patched web wrapper must be
  rechecked when nixpkgs or Nixflix Jellyfin packaging changes.
- Display preferences are per user and client. The service configures the
  declared admin user for the `emby` web client; other users or clients keep
  their own settings.
- The browser still fetches Google Sans, Material Icons and the upstream
  update check from Google, jsDelivr and GitHub. Self-hosting those assets is a
  separate change.
- Activated on the Pi on 2026-12-26 as generation 13 from commit `1b83b0c`.
  HTTP assets, the branding CSS, the admin display preferences and the browser
  rendering after a hard refresh were verified live; the Pi was rebooted so
  generation 13 is the booted system.
  See the [Abyss theme verification](../runbooks/media-verification.md#abyss-theme-verification-2026-12-26).
