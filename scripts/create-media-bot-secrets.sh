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
import time
import urllib.error
import urllib.request

token = os.environ["MEDIA_BOT_TOKEN"].strip()


def call(method, timeout=15):
    try:
        with urllib.request.urlopen(
            "https://api.telegram.org/bot" + token + "/" + method, timeout=timeout
        ) as response:
            return json.loads(response.read().decode("utf-8", "replace"))
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", "replace")[:300]
        raise RuntimeError("HTTP %s %s" % (exc.code, body)) from None


try:
    me = call("getMe")
except Exception as exc:
    print("Could not query Telegram getMe: " + str(exc).replace(token, "[redacted]"), file=sys.stderr)
    sys.exit(1)

if not me.get("ok"):
    print("Telegram getMe returned an error for the supplied token.", file=sys.stderr)
    sys.exit(1)

bot_username = (me.get("result") or {}).get("username") or "unknown"
print("Token belongs to bot: @" + bot_username, file=sys.stderr)

try:
    webhook = call("getWebhookInfo").get("result") or {}
    if webhook.get("url"):
        print(
            "This bot has a webhook configured; getUpdates is unavailable until it is removed.",
            file=sys.stderr,
        )
        sys.exit(1)
except Exception as exc:
    print("Could not query Telegram getWebhookInfo: " + str(exc).replace(token, "[redacted]"), file=sys.stderr)

chats = {}


def collect(updates):
    for update in updates:
        for field in (
            "message",
            "edited_message",
            "channel_post",
            "edited_channel_post",
            "my_chat_member",
            "chat_member",
        ):
            item = update.get(field) or {}
            chat = item.get("chat") or {}
            if "id" in chat:
                label = chat.get("title") or chat.get("username") or chat.get("first_name") or ""
                chats[str(chat["id"])] = (chat.get("type", "unknown"), label)
        callback = update.get("callback_query") or {}
        chat = (callback.get("message") or {}).get("chat") or {}
        if "id" in chat:
            label = chat.get("title") or chat.get("username") or chat.get("first_name") or ""
            chats[str(chat["id"])] = (chat.get("type", "unknown"), label)


print(
    "Waiting up to 60s for a message to @" + bot_username
    + ". Send /start (or any message) to that bot NOW.",
    file=sys.stderr,
)

for attempt in range(30):
    try:
        data = call("getUpdates", timeout=10)
    except Exception as exc:
        print("Could not query Telegram getUpdates: " + str(exc).replace(token, "[redacted]"), file=sys.stderr)
        sys.exit(1)
    if not data.get("ok"):
        print("Telegram getUpdates did not return ok: " + json.dumps(data)[:300], file=sys.stderr)
        sys.exit(1)
    collect(data.get("result", []))
    if chats:
        break
    if attempt and attempt % 10 == 0:
        print("Still waiting for a message to @" + bot_username + "...", file=sys.stderr)
    time.sleep(2)

if not chats:
    print(
        "No Telegram update found for @"
        + bot_username
        + ". Verify you are messaging @"
        + bot_username
        + " (not another bot), then send /start and rerun.",
        file=sys.stderr,
    )
    sys.exit(1)

for chat_id, (kind, label) in chats.items():
    print("candidate chat_id=%s type=%s label=%s" % (chat_id, kind, label), file=sys.stderr)

private = [chat_id for chat_id, (kind, _label) in chats.items() if kind == "private"]
chosen = private[0] if private else next(iter(chats))
if len(chats) > 1:
    print("Multiple chats found; using " + chosen + ". Set MEDIA_BOT_CHAT_ID to override.", file=sys.stderr)
print(("Detected chat ID via Telegram." if len(chats) == 1 else "Selected chat ID " + chosen + " via Telegram."), file=sys.stderr)
print(chosen)
PY
}

MEDIA_BOT_TOKEN="$(printf '%s' "$MEDIA_BOT_TOKEN" | tr -d '[:space:]')"
if [[ -z "${MEDIA_BOT_CHAT_ID:-}" ]]; then
  if detected="$(detect_chat_id)"; then
    MEDIA_BOT_CHAT_ID="$detected"
  fi
fi
if [[ -z "${MEDIA_BOT_CHAT_ID:-}" ]]; then
  while [[ -z "${MEDIA_BOT_CHAT_ID:-}" ]]; do
    read -r -p "Telegram chat ID (or Ctrl+C to abort): " MEDIA_BOT_CHAT_ID || exit 1
    MEDIA_BOT_CHAT_ID="$(printf '%s' "$MEDIA_BOT_CHAT_ID" | tr -d '[:space:]')"
  done
fi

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
