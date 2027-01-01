import importlib.util
import io
import json
import os
import unittest
import urllib.error
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock


def load_sender():
    root = Path(__file__).resolve().parents[1]
    module_path = root / "hosts" / "homelab-pi" / "telegram-send.py"
    spec = importlib.util.spec_from_file_location("telegram_send_test", module_path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FakeResponse:
    def __init__(self, status=200, body='{"ok":true}'):
        self.status = status
        self._body = body.encode("utf-8")

    def read(self):
        return self._body

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False


class TelegramSendTests(unittest.TestCase):
    def test_send_message_posts_expected_payload(self):
        sender = load_sender()
        captured = {}

        class Opener:
            def open(self, request, timeout):
                captured["url"] = request.full_url
                captured["timeout"] = timeout
                captured["body"] = request.data.decode("utf-8")
                return FakeResponse(200, '{"ok":true}')

        with mock.patch.dict(os.environ, {}, clear=True):
            sender.send_telegram_message("hello", token="abc", chat_id="123", api_base="https://api.example", opener=Opener())

        self.assertEqual(captured["url"], "https://api.example/botabc/sendMessage")
        self.assertEqual(captured["timeout"], 10)
        self.assertIn("chat_id=123", captured["body"])
        self.assertIn("text=hello", captured["body"])
        self.assertIn("disable_web_page_preview=true", captured["body"])

    def test_missing_token_or_chat_raises(self):
        sender = load_sender()
        with self.assertRaises(ValueError):
            sender.send_telegram_message("hello", token="", chat_id="123")
        with self.assertRaises(ValueError):
            sender.send_telegram_message("hello", token="abc", chat_id="")

    def test_empty_message_raises(self):
        sender = load_sender()
        with self.assertRaises(ValueError):
            sender.send_telegram_message("  \n", token="abc", chat_id="123")

    def test_http_error_is_reported_without_token(self):
        sender = load_sender()

        class Opener:
            def open(self, request, timeout):
                raise urllib.error.HTTPError(request.full_url, 500, "boom", hdrs=None, fp=None)

        with self.assertRaises(RuntimeError) as ctx:
            sender.send_telegram_message("hello", token="SECRET", chat_id="123", opener=Opener())
        self.assertIn("HTTP error 500", str(ctx.exception))
        self.assertNotIn("SECRET", str(ctx.exception))

    def test_api_rejection_is_reported(self):
        sender = load_sender()

        class Opener:
            def open(self, request, timeout):
                return FakeResponse(200, '{"ok":false}')

        with self.assertRaises(RuntimeError) as ctx:
            sender.send_telegram_message("hello", token="abc", chat_id="123", opener=Opener())
        self.assertIn("telegram API rejected the message", str(ctx.exception))

    def test_main_returns_error_codes(self):
        sender = load_sender()
        err = io.StringIO()
        with mock.patch.object(sender, "send_telegram_message", side_effect=ValueError("missing")), \
             mock.patch("sys.stdin", io.StringIO("hi")), \
             redirect_stderr(err), \
             self.assertRaises(SystemExit) as ctx:
            sender.main()
        self.assertEqual(ctx.exception.code, 2)
        self.assertIn("telegram: missing", err.getvalue())


if __name__ == "__main__":
    unittest.main()
