#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

target="${PI_TARGET:-benjamin@10.201.0.1}"
if ! command -v age >/dev/null 2>&1; then
  echo "age is required. Run: nix shell --inputs-from . nixpkgs#age -c $0 $*" >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required to read the Pi age recipient from the encrypted manifest." >&2
  exit 1
fi

recipient="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["sops"]["age"][0]["recipient"])' secrets/jellyfin-pilot.json)"
if [[ "$recipient" != age1* ]]; then
  echo "unexpected Pi age recipient in secrets/jellyfin-pilot.json" >&2
  exit 1
fi

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
commit="$(git rev-parse --short HEAD)"
output="${1:-$HOME/homelab-media-state-${stamp}-${commit}.tar.age}"
if [[ -e "$output" ]]; then
  echo "refusing to overwrite existing backup: $output" >&2
  exit 1
fi

services=(bazarr recyclarr qbittorrent seerr prowlarr sonarr radarr jellyfin)
stop_cmd="sudo -n systemctl stop ${services[*]}.service"
start_cmd="sudo -n systemctl start bazarr.service jellyfin-ready.target radarr-ready.target sonarr-ready.target prowlarr-ready.target qbittorrent-ready.target seerr-ready.target recyclarr-ready.target"

stopped=false
restart_services() {
  if [[ "$stopped" == true ]]; then
    echo "Restarting media services..." >&2
    ssh -o BatchMode=yes "$target" "$start_cmd" || echo "WARNING: restart command failed; inspect services on the Pi." >&2
  fi
}
cleanup() {
  restart_services
  if [[ -n "${output:-}" && -e "$output" && "${backup_ok:-false}" != true ]]; then
    rm -f "$output"
  fi
}
trap cleanup EXIT INT TERM

echo "Stopping media services on $target..."
ssh -o BatchMode=yes "$target" "$stop_cmd"
stopped=true

echo "Streaming application state to $output..."
( set -o pipefail
  ssh -o BatchMode=yes "$target" 'sudo -n tar -C / -cpf - var/lib/homelab-media var/lib/recyclarr' |
    age -r "$recipient" -o "$output"
)

backup_ok=true
restart_services
stopped=false
trap - EXIT INT TERM
chmod 0600 "$output"
echo "Backup complete: $output"
echo "Configuration commit: $(git rev-parse HEAD)"
