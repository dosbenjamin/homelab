# 0006: Build fresh-install images from the flake

- Status: Accepted
- Date: 2026-12-25

## Context

A freshly flashed headless machine has no SSH access until its network, users and
SSH configuration are applied. Installing a stock NixOS image and configuring it
after boot therefore requires local console access or a temporary provisioning
setup that does not exist yet.

NixOS 26.11 exposes image variants under `config.system.build.images` and
provides SD-card modules for aarch64 Raspberry Pi targets. The same pinned
nixpkgs input can build an image with the host configuration included, rather
than downloading a separate generic NixOS image and injecting configuration
afterward.

Secrets remain outside this artifact: the host age private key, Cloudflare
tunnel credentials, service API keys and other secrets must not be committed to
Git or embedded in a distributable image.

## Decision

Build fresh-install images from the same flake and host configuration used for
normal deployments.

- `scripts/build-install-image.sh <host> [output-dir]` evaluates
  `nixosConfigurations.<host>.config.system.build.images.<variant>` and builds
  the image. The default variant is `sd-card`; `NIXOS_IMAGE_VARIANT` overrides
  it.
- Nix fetches the pinned NixOS inputs automatically when they are not already
  available locally. The image output is copied to the requested directory
  (default: current directory) with its SHA-256 checksum reported.
- The exact Raspberry Pi model, boot medium and compatible image variant are
  verified during M1 before relying on the image.
- Images contain public declarative configuration only: hostname, network
  configuration, base module, SSH hardening and access controls that do not
  require secret material. Host age private keys, tunnel credentials, API
  tokens and decrypted secrets are not embedded.
- For the first headless boot, the image may contain the temporary LAN-only
  provisioning SSH public key from the host inventory. In M3, secrets and
  Cloudflare tunnel credentials are provisioned outside Git and Access for
  Infrastructure is verified; temporary provisioning access is then removed.
- Bringing Access for Infrastructure up on the very first boot requires an
  explicit secret-provisioning path (for example flash-time injection from an
  offline secret source). That is a separate decision and is not assumed by
  this image build.

## Consequences

- A fresh install can boot directly into the declared system without needing
  SSH access to prepare the machine first.
- Images must be rebuilt to pick up configuration changes; routine updates can
  still be deployed through the normal NixOS deployment path.
- Image builds are resource-intensive and should run on a capable
  matching-architecture machine. No image is produced before the host
  configuration and hardware facts exist.
- Building an `aarch64-linux` image from an Apple Silicon macOS host requires a
  configured Linux builder (a local VM or a remote SSH builder); macOS cannot
  build Linux derivations natively.
- Secret provisioning remains a separate bootstrap step. A fresh-install image
  is not by itself a full disaster-recovery artifact until the secret and
  break-glass procedures are tested.
