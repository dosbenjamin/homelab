#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

output="secrets/backup.json"
if [[ -e "$output" && "${OVERWRITE:-0}" != "1" ]]; then
  echo "Refusing to overwrite $output. Set OVERWRITE=1 to replace it." >&2
  exit 1
fi

if ! command -v sops >/dev/null 2>&1; then
  echo "sops is required. Run: nix shell --inputs-from . nixpkgs#sops -c $0 \"\$@\"" >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required to generate the Restic password." >&2
  exit 1
fi

recipient="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["sops"]["age"][0]["recipient"])' secrets/jellyfin.json)"
if [[ "$recipient" != age1* ]]; then
  echo "unexpected Pi age recipient in secrets/jellyfin.json" >&2
  exit 1
fi

prompt() {
  local var="$1" text="$2" secret="${3:-}"
  if [[ -z "${!var:-}" ]]; then
    if [[ "$secret" == "secret" ]]; then
      read -r -s -p "$text: " "$var"
      echo
    else
      read -r -p "$text: " "$var"
    fi
  fi
  if [[ -z "${!var:-}" ]]; then
    echo "missing $var" >&2
    exit 1
  fi
}

prompt R2_ACCOUNT_ID "Cloudflare R2 account ID"
prompt R2_BUCKET "Restic R2 bucket name"
prompt R2_ACCESS_KEY_ID "R2 access key ID"
prompt R2_SECRET_ACCESS_KEY "R2 secret access key" secret

generated_password=false
if [[ -z "${RESTIC_PASSWORD:-}" ]]; then
  RESTIC_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
  generated_password=true
fi

export R2_ACCOUNT_ID R2_BUCKET R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY RESTIC_PASSWORD

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
umask 077
plain="$tmpdir/backup.json"
python3 - "$plain" <<'PY'
import json
import os
import sys

payload = {
    "restic-password": os.environ["RESTIC_PASSWORD"],
    "r2-account-id": os.environ["R2_ACCOUNT_ID"],
    "r2-bucket": os.environ["R2_BUCKET"],
    "r2-access-key-id": os.environ["R2_ACCESS_KEY_ID"],
    "r2-secret-access-key": os.environ["R2_SECRET_ACCESS_KEY"],
}
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump(payload, handle, indent=2, sort_keys=True)
    handle.write("\n")
PY

sops --encrypt \
  --age "$recipient" \
  --input-type json \
  --output-type json \
  "$plain" > "$output.tmp"
chmod 0600 "$output.tmp"
mv "$output.tmp" "$output"

echo "Wrote $output (encrypted to the Pi age recipient)."
echo "Add it to Git before deploying so the flake includes it: git add $output"
if [[ "$generated_password" == true ]]; then
  echo
  echo "Save this Restic repository password in your password manager outside the Pi:"
  echo "$RESTIC_PASSWORD"
fi
