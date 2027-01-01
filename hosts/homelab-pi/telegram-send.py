import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request


def send_telegram_message(message, token=None, chat_id=None, api_base=None, opener=None, timeout=10):
    token = (token if token is not None else os.environ.get("TELEGRAM_BOT_TOKEN", "")).strip()
    chat_id = (chat_id if chat_id is not None else os.environ.get("TELEGRAM_CHAT_ID", "")).strip()
    if not token or not chat_id:
        raise ValueError("TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID missing")
    if not message.strip():
        raise ValueError("empty message")

    api_base = (api_base if api_base is not None else os.environ.get("HOMELAB_TELEGRAM_API_BASE", "https://api.telegram.org")).rstrip("/")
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
    open_url = opener.open if opener is not None else urllib.request.urlopen
    try:
        with open_url(request, timeout=timeout) as response:
            body = response.read().decode("utf-8", "replace")
            data = json.loads(body)
            if response.status != 200 or not data.get("ok"):
                raise RuntimeError("telegram API rejected the message")
    except urllib.error.HTTPError as exc:
        raise RuntimeError("HTTP error " + str(exc.code)) from exc
    except Exception as exc:
        detail = str(exc).replace(token, "[redacted]")
        raise RuntimeError("send failed: " + detail) from exc


def main():
    try:
        send_telegram_message(sys.stdin.read())
    except ValueError as exc:
        print("telegram: " + str(exc), file=sys.stderr)
        sys.exit(2)
    except Exception as exc:
        print("telegram: " + str(exc), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
