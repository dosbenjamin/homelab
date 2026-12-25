#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/build-install-image.sh <host> [output-dir]

Build a configured NixOS install image from nixosConfigurations.<host> in the
current flake and copy the artifact into output-dir (default: current directory).

- The host configuration must exist in nixosConfigurations and expose the
  requested image variant (default: sd-card; override with NIXOS_IMAGE_VARIANT).
- Pinned NixOS inputs are fetched automatically by Nix if they are not already
  available locally.
- The image contains public declarative configuration only. Never place host
  private keys, tunnel credentials, API tokens or decrypted secrets in the
  flake or bake them into the image.
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -lt 1 || $# -gt 2 ]]; then
  usage >&2
  exit 2
fi

host=$1
invocation_dir=$PWD
output_dir=${2:-$invocation_dir}
if [[ "$output_dir" != /* ]]; then
  output_dir="${invocation_dir}/${output_dir}"
fi

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

if [[ $(uname -s) == Darwin ]]; then
  echo "Warning: building an aarch64-linux NixOS image from macOS requires a configured Linux builder (local VM or remote builder)." >&2
fi

variant=${NIXOS_IMAGE_VARIANT:-sd-card}
nix_cmd=(nix --extra-experimental-features "nix-command flakes")

# Match Nix's Git worktree semantics when the flake is tracked, so untracked
# build artifacts in the repository are not copied into the flake source.
if git rev-parse --is-inside-work-tree >/dev/null 2>&1 &&
  git ls-files --error-unmatch flake.nix >/dev/null 2>&1; then
  flake_ref="."
else
  flake_ref="path:${repo_root}"
fi

image_attr="nixosConfigurations.${host}.config.system.build.images.${variant}"

echo "==> Evaluating ${flake_ref}#${image_attr}"
if ! image_relative_path=$("${nix_cmd[@]}" eval --raw "${flake_ref}#${image_attr}.passthru.filePath"); then
  cat >&2 <<EOF
error: could not evaluate ${flake_ref}#${image_attr}.
Ensure nixosConfigurations.${host} exists in flake.nix and exposes the '${variant}' image variant.
EOF
  exit 1
fi

echo "==> Building ${flake_ref}#${image_attr}"
if ! output_path=$("${nix_cmd[@]}" build --no-link --print-out-paths "${flake_ref}#${image_attr}"); then
  echo "error: failed to build the configured image for host '${host}'." >&2
  exit 1
fi

image_source="${output_path}/${image_relative_path}"
if [[ ! -f "$image_source" ]]; then
  echo "error: built output does not contain expected image at '${image_relative_path}'." >&2
  exit 1
fi

mkdir -p "$output_dir"
image_name=$(basename "$image_relative_path")
destination="${output_dir}/${image_name}"
cp -f "$image_source" "$destination"

if command -v sha256sum >/dev/null 2>&1; then
  checksum=$(sha256sum "$destination" | awk '{print $1}')
elif command -v shasum >/dev/null 2>&1; then
  checksum=$(shasum -a 256 "$destination" | awk '{print $1}')
else
  echo "error: neither sha256sum nor shasum is available to compute the image checksum." >&2
  exit 1
fi

echo "==> Wrote ${destination}"
echo "==> SHA-256: ${checksum}"
