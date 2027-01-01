import importlib.util
import io
import json
import os
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock


def load_bot(env=None):
    env = env or {}
    root = Path(__file__).resolve().parents[1]
    module_path = root / "hosts" / "homelab-pi" / "media-bot.py"
    with tempfile.TemporaryDirectory() as tmp:
        base = {
            "TELEGRAM_BOT_TOKEN": "test-token",
            "TELEGRAM_CHAT_ID": "123",
            "SEERR_API_KEY": "seerr",
            "PROWLARR_API_KEY": "prowlarr",
            "RADARR_API_KEY": "radarr",
            "SONARR_API_KEY": "sonarr",
            "QBITTORRENT_PASSWORD": "qbit",
            "STATE_DIRECTORY": tmp,
        }
        base.update(env)
        with mock.patch.dict(os.environ, base, clear=False):
            spec = importlib.util.spec_from_file_location("media_bot_test", module_path)
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            module.STATE_DIR = Path(tmp)
            module.STATE_FILE = module.STATE_DIR / "state.json"
            module.STATE = {"pending_grabs": {}}
            module.PENDING = {}
            module.LAST_PENDING = {}
            return module


class MediaBotTests(unittest.TestCase):
    def test_normalized_release_name_strips_brackets_and_extension(self):
        bot = load_bot()
        value = bot.normalized_release_name("[Torrent9] Frozen.II.2019.FRENCH.1080p.mkv")
        self.assertEqual(value, "frozen ii 2019 french 1080p")

    def test_magnet_info_hash_decodes_base32(self):
        bot = load_bot()
        magnet = "magnet:?xt=urn:btih:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
        self.assertEqual(bot.magnet_info_hash(magnet), "00" * 20)

    def test_profile_key_from_id_maps_arr_profile(self):
        bot = load_bot()
        with mock.patch.object(bot, "quality_profiles", return_value=[{"id": 7, "name": "VF 1080p"}]):
            self.assertEqual(bot.profile_key_from_id("radarr", 7), "vf")
            self.assertIsNone(bot.profile_key_from_id("radarr", 99))

    def test_torrent_matches_media_uses_year_for_movies(self):
        bot = load_bot()
        movie = {
            "title": "Frozen",
            "originalTitle": "Frozen",
            "year": 2013,
            "alternateTitles": [],
        }
        self.assertFalse(
            bot.torrent_matches_media("Frozen.II.2019.MULTI.1080p", movie, "movie")
        )
        self.assertTrue(
            bot.torrent_matches_media("Frozen.2013.FRENCH.1080p.BluRay", movie, "movie")
        )

    def test_find_existing_torrent_matches_normalized_title(self):
        bot = load_bot()
        release = {"title": "The.Movie.2024.FRENCH.1080p.WEB.x264-GRP"}
        torrents = [{"name": "The Movie 2024 FRENCH 1080p WEB x264 GRP", "hash": "abc"}]
        found = bot.find_existing_torrent(release, torrents=torrents)
        self.assertEqual(found["hash"], "abc")

    def test_read_only_blocks_seerr_request_creation(self):
        bot = load_bot({"MEDIA_BOT_READ_ONLY": "1"})
        bot.DRY_RUN = True
        pid = bot.new_pending(
            123,
            "request_confirm",
            media_type="movie",
            tmdb_id=42,
            profile="vf",
            display_title="Test Movie",
            year="2024",
            selected_seasons=[],
        )
        with mock.patch.object(bot, "seerr_requests", return_value=[]), \
             mock.patch.object(bot, "seerr_profile_id", return_value=(1, 10)), \
             mock.patch.object(bot, "seerr_api") as seerr_api, \
             mock.patch.object(bot, "send_message") as send_message:
            bot.create_seerr_request(pid, 123)
        seerr_api.assert_not_called()
        send_message.assert_called_once()
        self.assertIn("Read-only mode", send_message.call_args.args[0])
        self.assertIn(pid, bot.PENDING)

    def test_read_only_blocks_manual_grab(self):
        bot = load_bot({"MEDIA_BOT_READ_ONLY": "1"})
        bot.DRY_RUN = True
        release = {"title": "Test.Release.2024.FRENCH.1080p", "downloadUrl": "magnet:?xt=urn:btih:abc"}
        assessment = {"verdict": "MATCHES PROFILE"}
        pid = bot.new_pending(
            123,
            "grab_confirm",
            candidate=(release, assessment),
            media_type="movie",
            tmdb_id=42,
            arr_id=7,
            title="Test Movie",
            profile="vf",
        )
        with mock.patch.object(bot, "seerr_requests", return_value=[{"media": {"tmdbId": 42}, "type": "movie"}]), \
             mock.patch.object(bot, "arr_imported", return_value=False), \
             mock.patch.object(bot, "arr_queue_count", return_value=0), \
             mock.patch.object(bot, "find_existing_torrent", return_value=None), \
             mock.patch.object(bot, "resolve_download") as resolve_download, \
             mock.patch.object(bot, "send_message") as send_message:
            bot.grab_candidate(pid, 123)
        resolve_download.assert_not_called()
        self.assertIn("Read-only mode", send_message.call_args.args[0])
        self.assertIn(pid, bot.PENDING)

    def test_read_only_blocks_cancel_execution(self):
        bot = load_bot({"MEDIA_BOT_READ_ONLY": "1"})
        bot.DRY_RUN = True
        pid = bot.new_pending(123, "cancel_confirm", request_id=9, result={"id": 42, "mediaType": "movie"})
        with mock.patch.object(bot, "seerr_requests") as seerr_requests, \
             mock.patch.object(bot, "send_message") as send_message:
            bot.execute_cancel(pid, 123)
        seerr_requests.assert_not_called()
        send_message.assert_called_once()
        self.assertIn("Read-only mode", send_message.call_args.args[0])
        self.assertIn(pid, bot.PENDING)

    def test_help_mentions_read_only_mode(self):
        bot = load_bot({"MEDIA_BOT_READ_ONLY": "1"})
        self.assertIn("Read-only mode is enabled", bot.help_text())

    def test_cancel_imported_reason_blocks_available_movie(self):
        bot = load_bot()
        reason = bot.cancel_imported_reason("movie", {"hasFile": True}, {"media": {"status": 5}}, set())
        self.assertIn("already available", reason.lower())

    def test_cancel_imported_reason_blocks_imported_movie_without_seerr_available(self):
        bot = load_bot()
        reason = bot.cancel_imported_reason("movie", {"hasFile": True}, {"media": {"status": 4}}, set())
        self.assertIn("Radarr already has the imported movie file", reason)


if __name__ == "__main__":
    unittest.main()
