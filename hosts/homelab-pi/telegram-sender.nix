{ pkgs }:
pkgs.writeScriptBin "homelab-telegram-send" ''
  #!${pkgs.python3}/bin/python3
  import json
  import os
  import sys
  import urllib.error
  import urllib.parse
  import urllib.request

  token = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
  chat_id = os.environ.get("TELEGRAM_CHAT_ID", "").strip()
  if not token or not chat_id:
      print("telegram: TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID missing", file=sys.stderr)
      sys.exit(2)

  message = sys.stdin.read()
  if not message.strip():
      print("telegram: empty message", file=sys.stderr)
      sys.exit(2)

  api_base = os.environ.get("HOMELAB_TELEGRAM_API_BASE", "https://api.telegram.org").rstrip("/")
  payload = urllib.parse.urlencode(
      {
          "chat_id": chat_id,
          "text": message,
          "disable_web_page_preview": "true",
      }
  ).encode("utf-8")
  request = urllib.request.Request(
      api_base + "/bot" + token + "/sendMessage",
      data=payload,
      method="POST",
  )
  try:
      with urllib.request.urlopen(request, timeout=10) as response:
          body = response.read().decode("utf-8", "replace")
          data = json.loads(body)
          if response.status != 200 or not data.get("ok"):
              raise RuntimeError("telegram API rejected the message")
  except urllib.error.HTTPError as exc:
      print("telegram: HTTP error " + str(exc.code), file=sys.stderr)
      sys.exit(1)
  except Exception as exc:
      detail = str(exc).replace(token, "[redacted]")
      print("telegram: send failed: " + detail, file=sys.stderr)
      sys.exit(1)
''
