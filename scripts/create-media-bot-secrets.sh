#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

output="secrets/media-bot.json"
if [[ -e "$output" && "${OVERWRITE:-0}" != "1" ]]; then
  echo "Refusing to overwrite $output. Set OVERWRITE=1 to replace it." >&2
  exit 1
fi

if ! command -v sops >/dev/null 2>&1; then
  echo "sops is required. Run: nix shell --inputs-from . nixpkgs#sops -c $0 \"\$@\"" >&2
  exit 1
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required to query Telegram if chat ID detection is needed." >&2
  exit 1
fi

recipient="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["sops"]["age"][0]["recipient"])' secrets/jellyfin.json)"
if [[ "$recipient" != age1* ]]; then
  echo "unexpected Pi age recipient in secrets/jellyfin.json" >&2
  exit 1
fi

if [[ -z "${MEDIA_BOT_TOKEN:-}" ]]; then
  read -r -s -p "Dedicated media bot token (from BotFather): " MEDIA_BOT_TOKEN
  echo
fi
if [[ -z "${MEDIA_BOT_TOKEN:-}" ]]; then
  echo "missing MEDIA_BOT_TOKEN" >&2
  exit 1
fi

detect_chat_id() {
  MEDIA_BOT_TOKEN="$MEDIA_BOT_TOKEN" python3 - <<'PY'
import json
import os
import sys
import urllib.request

token = os.environ["MEDIA_BOT_TOKEN"]
try:
    with urllib.request.urlopen(
        "https://api.telegram.org/bot" + token + "/getUpdates", timeout=15
    ) as response:
        data = json.loads(response.read().decode("utf-8", "replace"))
except Exception as exc:
    print("Could not query Telegram getUpdates: " + str(exc).replace(token, "[redacted]"), file=sys.stderr)
    sys.exit(1)

if not data.get("ok"):
    print("Telegram getUpdates did not return ok", file=sys.stderr)
    sys.exit(1)

chats = {}
for update in data.get("result", []):
    for field in ("message", "edited_message", "channel_post"):
        message = update.get(field) or {}
        chat = message.get("chat") or {}
        if "id" in chat:
            label = chat.get("title") or chat.get("username") or chat.get("first_name") or ""
            chats[str(chat["id"])] = (chat.get("type", "unknown"), label)
for chat_id, (kind, label) in chats.items():
    print("candidate chat_id=%s type=%s label=%s" % (chat_id, kind, label))
PY
}

if [[ -z "${MEDIA_BOT_CHAT_ID:-}" ]]; then
  echo "Send a message to the dedicated bot from the private chat, then press Enter."
  read -r -p "Press Enter to detect chat ID, or type it now: " reply
  MEDIA_BOT_CHAT_ID="${reply:-}"
  if [[ -z "$MEDIA_BOT_CHAT_ID" ]]; then
    detect_chat_id || true
  fi
fi
while [[ -z "${MEDIA_BOT_CHAT_ID:-}" ]]; do
  read -r -p "Telegram chat ID: " MEDIA_BOT_CHAT_ID
done

export MEDIA_BOT_TOKEN MEDIA_BOT_CHAT_ID

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
umask 077
plain="$tmpdir/media-bot.json"
python3 - "$plain" <<'PY'
import json
import os
import sys

payload = {
    "bot-token": os.environ["MEDIA_BOT_TOKEN"],
    "chat-id": os.environ["MEDIA_BOT_CHAT_ID"],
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
echo "After deployment, check the service with: sudo -n systemctl status homelab-media-bot.service"
