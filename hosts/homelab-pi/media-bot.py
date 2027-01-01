import base64
import concurrent.futures
import hashlib
import html
import json
import os
import re
import secrets
import shlex
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

TG_TOKEN = os.environ.get("TELEGRAM_BOT_TOKEN", "")
TG_CHAT_ID_RAW = os.environ.get("TELEGRAM_CHAT_ID", "0")
try:
    TG_CHAT_ID = int(TG_CHAT_ID_RAW)
except ValueError:
    TG_CHAT_ID = 0
SEERR_URL = os.environ.get("SEERR_URL", "http://10.201.0.2:5055")
PROWLARR_URL = os.environ.get("PROWLARR_URL", "http://127.0.0.1:9696")
RADARR_URL = os.environ.get("RADARR_URL", "http://127.0.0.1:7878")
SONARR_URL = os.environ.get("SONARR_URL", "http://127.0.0.1:8989")
QBIT_URL = os.environ.get("QBITTORRENT_URL", "http://127.0.0.1:8282")
SEERR_API_KEY = os.environ.get("SEERR_API_KEY", "")
PROWLARR_API_KEY = os.environ.get("PROWLARR_API_KEY", "")
RADARR_API_KEY = os.environ.get("RADARR_API_KEY", "")
SONARR_API_KEY = os.environ.get("SONARR_API_KEY", "")
QBIT_PASSWORD = os.environ.get("QBITTORRENT_PASSWORD", "")
STATE_DIR = Path(os.environ.get("STATE_DIRECTORY", "/var/lib/homelab-media-bot"))
STATE_FILE = STATE_DIR / "state.json"
DRY_RUN = False
READ_ONLY = os.environ.get("MEDIA_BOT_READ_ONLY", "").lower() in ("1", "true", "yes")
PENDING = {}
LAST_PENDING = {}
STATE = {"pending_grabs": {}}

PROFILES = {
    "vostfr": {"name": "VOSTFR 1080p", "kind": "1080"},
    "vf": {"name": "VF 1080p", "kind": "1080"},
    "vostfr4k": {"name": "VOSTFR 4K", "kind": "4k"},
    "vf4k": {"name": "VF 4K", "kind": "4k"},
}
PROFILE_ALIASES = {
    "vostfr": "vostfr",
    "vf": "vf",
    "vostfr4k": "vostfr4k",
    "vostfr-4k": "vostfr4k",
    "vf4k": "vf4k",
    "vf-4k": "vf4k",
}
REQUEST_STATUS = {1: "pending", 2: "approved", 3: "declined", 4: "failed", 5: "completed"}
MEDIA_STATUS = {1: "unknown", 2: "pending", 3: "processing", 4: "partially available", 5: "available"}
ROMAN_TO_ARABIC = {"II": "2", "III": "3", "IV": "4", "V": "5", "VI": "6", "VII": "7", "VIII": "8", "IX": "9", "X": "10"}
ARABIC_TO_ROMAN = {v: k for k, v in ROMAN_TO_ARABIC.items()}
FRENCH_MARKERS = re.compile(r"\b(french|truefrench|vff|vf2|vfq|vfi)\b", re.I)
VOSTFR_MARKERS = re.compile(r"\b(vostfr|subfrench|sub-fr)\b", re.I)
MULTI_MARKER = re.compile(r"\bmulti\b", re.I)

_RADARR_CUSTOM_FORMATS = None
_QBIT_OPENER = None


def log(message):
    print(message, file=sys.stderr, flush=True)


def audit(message):
    print("audit: " + safe_text(message), file=sys.stderr, flush=True)


def safe_text(value):
    return str(value).replace("\x00", "")


def http_raw(method, url, headers=None, data=None, timeout=30):
    request = urllib.request.Request(url, data=data, headers=headers or {}, method=method)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as exc:
        try:
            body = exc.read()
        except Exception:
            body = b""
        return exc.code, body
    except Exception as exc:
        return None, str(exc).encode("utf-8", "replace")


def http_json(method, url, headers=None, body=None, timeout=30):
    hdrs = dict(headers or {})
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    status, payload = http_raw(method, url, hdrs, data, timeout)
    try:
        parsed = json.loads(payload.decode("utf-8", "replace")) if payload else None
    except Exception:
        parsed = payload.decode("utf-8", "replace")[:1000]
    return status, parsed


def seerr_api(method, path, body=None):
    return http_json(
        method,
        SEERR_URL + path,
        {"X-Api-Key": SEERR_API_KEY, "Accept": "application/json"},
        body,
        30,
    )


def radarr_api(method, path, body=None, timeout=30):
    return http_json(
        method,
        RADARR_URL + path,
        {"X-Api-Key": RADARR_API_KEY, "Accept": "application/json"},
        body,
        timeout,
    )


def sonarr_api(method, path, body=None, timeout=30):
    return http_json(
        method,
        SONARR_URL + path,
        {"X-Api-Key": SONARR_API_KEY, "Accept": "application/json"},
        body,
        timeout,
    )


def prowlarr_api(path):
    return http_json(
        "GET",
        PROWLARR_URL + path,
        {"X-Api-Key": PROWLARR_API_KEY, "Accept": "application/json"},
        None,
        120,
    )


# ---------------------------------------------------------------------------
# Telegram
# ---------------------------------------------------------------------------


def tg_call(method, payload=None, timeout=40):
    if not TG_TOKEN:
        return None
    url = "https://api.telegram.org/bot" + TG_TOKEN + "/" + method
    status, data = http_json("POST", url, {"Content-Type": "application/json"}, payload or {}, timeout)
    if status != 200 or not isinstance(data, dict) or not data.get("ok"):
        log("telegram: " + method + " failed: HTTP " + str(status))
        return None
    return data.get("result")


def chunks(text, size=3900):
    while text:
        yield text[:size]
        text = text[size:]


def send_message(text, reply_markup=None):
    if DRY_RUN:
        print("--- message ---")
        print(text)
        if reply_markup:
            for row in reply_markup.get("inline_keyboard", []):
                print("buttons:", [b.get("text") + " -> " + b.get("callback_data", "") for b in row])
        return None
    result = None
    for index, piece in enumerate(chunks(text)):
        kwargs = {"chat_id": TG_CHAT_ID, "text": piece, "disable_web_page_preview": True}
        if reply_markup is not None and index == 0:
            kwargs["reply_markup"] = reply_markup
        result = tg_call("sendMessage", kwargs)
    return result


def edit_message(chat_id, message_id, text, reply_markup=None):
    if DRY_RUN:
        send_message(text, reply_markup)
        return
    payload = {
        "chat_id": chat_id,
        "message_id": message_id,
        "text": text[:4000],
        "disable_web_page_preview": True,
    }
    if reply_markup is not None:
        payload["reply_markup"] = reply_markup
    tg_call("editMessageText", payload)


def answer_callback(callback_id, text=""):
    if DRY_RUN:
        return
    payload = {"callback_query_id": callback_id}
    if text:
        payload["text"] = text
    tg_call("answerCallbackQuery", payload, 10)


def buttons(rows):
    return {"inline_keyboard": rows}


def button(text, data):
    return {"text": text, "callback_data": data[:64]}


# ---------------------------------------------------------------------------
# State and pending actions
# ---------------------------------------------------------------------------


def load_state():
    global STATE
    try:
        STATE = json.loads(STATE_FILE.read_text())
        if not isinstance(STATE.get("pending_grabs"), dict):
            STATE["pending_grabs"] = {}
    except Exception:
        STATE = {"pending_grabs": {}}


def save_state():
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        temporary = STATE_FILE.with_suffix(".tmp")
        temporary.write_text(json.dumps(STATE, indent=2, sort_keys=True) + "\n")
        os.chmod(temporary, 0o600)
        os.replace(temporary, STATE_FILE)
    except Exception as exc:
        log("state write failed: " + str(exc))


def new_pending(chat_id, kind, **data):
    now = time.time()
    for pid, value in list(PENDING.items()):
        if now - value.get("created", 0) > 900:
            PENDING.pop(pid, None)
    pid = secrets.token_hex(4)
    PENDING[pid] = {"kind": kind, "chat_id": chat_id, "created": now, **data}
    LAST_PENDING[chat_id] = pid
    return pid


# ---------------------------------------------------------------------------
# Seerr / Arr helpers
# ---------------------------------------------------------------------------


def seerr_search(query, page=1):
    encoded = urllib.parse.quote(query, safe="")
    status, data = seerr_api("GET", "/api/v1/search?query=" + encoded + "&page=" + str(page) + "&language=en")
    if status != 200 or not isinstance(data, dict):
        return []
    return [x for x in data.get("results", []) if x.get("mediaType") in ("movie", "tv")]


def title_token_sets(title):
    text = unicodedata.normalize("NFKD", str(title or ""))
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    variants = roman_arabic_variants(text)
    result = []
    for variant in variants:
        words = re.findall(r"[a-z0-9]+", variant.lower())
        if words:
            result.append(set(words))
    return result


def rank_seerr_results(query, results):
    query_sets = title_token_sets(query)

    def score(result):
        titles = [
            result.get("title"),
            result.get("originalTitle"),
            result.get("name"),
            result.get("originalName"),
        ]
        best = 0.0
        for title in titles:
            if not title:
                continue
            for cand_tokens in title_token_sets(title):
                for query_tokens in query_sets:
                    overlap = len(query_tokens & cand_tokens)
                    extra = len(cand_tokens - query_tokens)
                    missing = len(query_tokens - cand_tokens)
                    value = overlap * 10.0 - extra * 1.5 - missing * 4.0
                    if cand_tokens == query_tokens:
                        value += 100.0
                    best = max(best, value)
        best += float(result.get("popularity") or 0) / 100000.0
        return best

    return sorted(results, key=score, reverse=True)


def seerr_requests():
    status, data = seerr_api("GET", "/api/v1/request?take=100&skip=0&sort=modified&filter=all")
    if status != 200 or not isinstance(data, dict):
        return []
    return data.get("results", [])


def request_matches(requests, media_type, tmdb_id):
    return [
        r
        for r in requests
        if (r.get("media") or {}).get("tmdbId") == tmdb_id and r.get("type") == media_type
    ]


def seerr_tv_details(tmdb_id):
    status, data = seerr_api("GET", "/api/v1/tv/" + str(tmdb_id) + "?language=en")
    if status != 200 or not isinstance(data, dict):
        return None
    return data


_ORIGINAL_LANGUAGE_CACHE = {}


def original_language(result):
    if not isinstance(result, dict):
        return None
    for key in ("originalLanguage", "original_language"):
        value = result.get(key)
        if value:
            return str(value).lower()
    media_type = result.get("mediaType")
    tmdb_id = result.get("id")
    if media_type not in ("movie", "tv") or tmdb_id is None:
        return None
    cache_key = (media_type, tmdb_id)
    if cache_key in _ORIGINAL_LANGUAGE_CACHE:
        return _ORIGINAL_LANGUAGE_CACHE[cache_key]
    status, data = seerr_api("GET", "/api/v1/" + media_type + "/" + str(tmdb_id) + "?language=en")
    language = None
    if status == 200 and isinstance(data, dict):
        for key in ("originalLanguage", "original_language"):
            value = data.get(key)
            if value:
                language = str(value).lower()
                break
    _ORIGINAL_LANGUAGE_CACHE[cache_key] = language
    return language


def is_french_original(result):
    return original_language(result) == "fr"


def default_profile_key(result):
    return "vf" if is_french_original(result) else "vostfr"


def seerr_profile_id(kind, profile_name):
    settings_path = "/api/v1/settings/" + kind
    status, servers = seerr_api("GET", settings_path)
    if status != 200 or not isinstance(servers, list) or not servers:
        return None, None
    server = next((s for s in servers if s.get("isDefault")), servers[0])
    server_id = server.get("id")
    # Use the Arr API directly for the profile list; Seerr's Sonarr profiles
    # route is not consistently available across versions.
    if kind == "radarr":
        status, profiles = radarr_api("GET", "/api/v3/qualityprofile")
    else:
        status, profiles = sonarr_api("GET", "/api/v3/qualityprofile")
    if status != 200 or not isinstance(profiles, list):
        return server_id, None
    match = next((p for p in profiles if p.get("name") == profile_name), None)
    if not match:
        return server_id, None
    return server_id, match.get("id")


def radarr_movies():
    status, data = radarr_api("GET", "/api/v3/movie")
    return data if status == 200 and isinstance(data, list) else []


def radarr_movie_by_tmdb(tmdb_id):
    for movie in radarr_movies():
        if movie.get("tmdbId") == tmdb_id:
            return movie
    return None


def sonarr_series():
    status, data = sonarr_api("GET", "/api/v3/series")
    return data if status == 200 and isinstance(data, list) else []


def sonarr_series_by_tmdb(tmdb_id):
    for series in sonarr_series():
        if series.get("tmdbId") == tmdb_id:
            return series
    return None


def arr_imported(media_type, tmdb_id):
    if media_type == "movie":
        movie = radarr_movie_by_tmdb(tmdb_id)
        return bool(movie and movie.get("hasFile"))
    series = sonarr_series_by_tmdb(tmdb_id)
    stats = (series or {}).get("statistics") or {}
    return bool(series and stats.get("episodeFileCount", 0) > 0)


def arr_queue_count(media_type, arr_id):
    if media_type == "movie":
        status, queue = radarr_api("GET", "/api/v3/queue?pageSize=50")
    else:
        status, queue = sonarr_api("GET", "/api/v3/queue?pageSize=50")
    if status != 200 or not isinstance(queue, dict):
        return 0
    field = "movieId" if media_type == "movie" else "seriesId"
    return sum(1 for entry in queue.get("records", []) if entry.get(field) == arr_id)


def resolve_media(seerr_media, profile_key=None):
    """Resolve a Seerr search result into Radarr/Sonarr metadata."""
    media_type = seerr_media.get("mediaType")
    tmdb_id = seerr_media.get("id")
    if media_type == "movie":
        return radarr_movie_by_tmdb(tmdb_id)
    if media_type == "tv":
        return sonarr_series_by_tmdb(tmdb_id)
    return None


# ---------------------------------------------------------------------------
# qBittorrent
# ---------------------------------------------------------------------------


def qbt_request(method, path, data=None, headers=None, opener=None):
    global _QBIT_OPENER
    import http.cookiejar

    if opener is None:
        if _QBIT_OPENER is None:
            jar = http.cookiejar.CookieJar()
            _QBIT_OPENER = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
        opener = _QBIT_OPENER
        login_data = urllib.parse.urlencode(
            {"username": "admin", "password": QBIT_PASSWORD}
        ).encode("utf-8")
        login_req = urllib.request.Request(
            QBIT_URL + "/api/v2/auth/login",
            data=login_data,
            method="POST",
            headers={"Content-Type": "application/x-www-form-urlencoded"},
        )
        try:
            opener.open(login_req, timeout=10).read()
        except Exception as exc:
            raise RuntimeError("qBittorrent login failed: " + str(exc))
    request = urllib.request.Request(
        QBIT_URL + path,
        data=data,
        method=method,
        headers=headers or {},
    )
    with opener.open(request, timeout=30) as response:
        return response.read()


def qbt_torrents():
    try:
        return json.loads(qbt_request("GET", "/api/v2/torrents/info").decode("utf-8", "replace"))
    except Exception as exc:
        log("qbt list failed: " + str(exc))
        return []


def qbt_categories():
    try:
        return json.loads(qbt_request("GET", "/api/v2/torrents/categories").decode("utf-8", "replace"))
    except Exception:
        return {}


def normalized_release_name(text):
    value = re.sub(r"\[[^\]]*\]", " ", str(text or ""))
    value = re.sub(r"\.(?:mkv|mp4|m4v|avi|mov|ts|wmv)$", "", value, flags=re.I)
    return " ".join(re.findall(r"[a-z0-9]+", value.lower()))


def release_titles_match(first, second):
    if not first or not second:
        return False
    first_normalized = normalized_release_name(first)
    second_normalized = normalized_release_name(second)
    if first_normalized and first_normalized == second_normalized:
        return True
    first_lower = str(first).lower()
    second_lower = str(second).lower()
    return first_lower in second_lower or second_lower in first_lower


def magnet_info_hash(link):
    match = re.search(r"xt=urn:btih:([0-9a-fA-F]{40}|[A-Z2-7]{32})", link or "")
    if not match:
        return None
    value = match.group(1)
    if len(value) == 32:
        try:
            return base64.b32decode(value.upper()).hex()
        except Exception:
            return None
    return value.lower()


def torrent_info_hash(torrent_bytes):
    def skip(data, index):
        marker = data[index:index + 1]
        if marker == b"i":
            return data.index(b"e", index) + 1
        if marker in (b"l", b"d"):
            index += 1
            while data[index:index + 1] != b"e":
                index = skip(data, index)
                if marker == b"d":
                    index = skip(data, index)
            return index + 1
        colon = data.index(b":", index)
        length = int(data[index:colon])
        return colon + 1 + length

    try:
        if torrent_bytes[:1] != b"d":
            return None
        index = 1
        while torrent_bytes[index:index + 1] != b"e":
            key_end = skip(torrent_bytes, index)
            key = torrent_bytes[index:key_end]
            value_start = key_end
            value_end = skip(torrent_bytes, value_start)
            if key == b"4:info":
                return hashlib.sha1(torrent_bytes[value_start:value_end]).hexdigest()
            index = value_end
    except Exception:
        return None
    return None


def find_existing_torrent(release, torrents=None, torrent_hash=None):
    if torrents is None:
        torrents = qbt_torrents()
    if torrent_hash:
        for torrent in torrents:
            if str(torrent.get("hash", "")).lower() == str(torrent_hash).lower():
                return torrent
    for torrent in torrents:
        if release_titles_match(release.get("title", ""), torrent.get("name", "")):
            return torrent
    return None


def qbt_progress_text(torrent):
    progress = float(torrent.get("progress") or 0) * 100
    state = str(torrent.get("state") or "unknown")
    if progress >= 99.999:
        if state == "stalledUP":
            return "%.1f%% complete (seeding, no peers)" % progress
        return "%.1f%% complete" % progress
    speed = float(torrent.get("dlspeed") or 0) / 1024
    try:
        eta_value = int(torrent.get("eta"))
    except (TypeError, ValueError):
        eta_value = None
    if eta_value is None or eta_value <= 0 or eta_value >= 8640000:
        eta_text = "unknown"
    else:
        eta_text = "%ss" % eta_value
    return "%.1f%% %s, %.1f KB/s, ETA %s" % (progress, state, speed, eta_text)


def qbt_add_link(link, category, save_path=None):
    if not save_path:
        categories = qbt_categories()
        save_path = (categories.get(category) or {}).get("savePath") or (
            "/srv/homelab-media/downloads/torrent/" + category
        )
    audit("qbt_add_link category=%s save_path=%s" % (category, save_path))
    form = urllib.parse.urlencode(
        {
            "urls": link,
            "savepath": save_path,
            "category": category,
            "autoTMM": "false",
            "paused": "false",
        }
    ).encode("utf-8")
    raw = qbt_request(
        "POST",
        "/api/v2/torrents/add",
        data=form,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
    )
    return raw.decode("utf-8", "replace")


def qbt_add_torrent_bytes(torrent_bytes, filename, category, save_path=None):
    if not save_path:
        categories = qbt_categories()
        save_path = (categories.get(category) or {}).get("savePath") or (
            "/srv/homelab-media/downloads/torrent/" + category
        )
    audit("qbt_add_torrent category=%s save_path=%s filename=%s" % (category, save_path, filename))
    boundary = "----homelab" + secrets.token_hex(8)
    parts = []

    def field(name, value):
        parts.append(
            (
                "--"
                + boundary
                + '\r\nContent-Disposition: form-data; name="'
                + name
                + '"\r\n\r\n'
                + str(value)
                + "\r\n"
            ).encode("utf-8")
        )

    field("savepath", save_path)
    field("category", category)
    field("autoTMM", "false")
    field("paused", "false")
    parts.append(
        (
            "--"
            + boundary
            + '\r\nContent-Disposition: form-data; name="torrents"; filename="'
            + filename
            + '"\r\nContent-Type: application/x-bittorrent\r\n\r\n'
        ).encode("utf-8")
        + torrent_bytes
        + b"\r\n"
    )
    parts.append(("--" + boundary + "--\r\n").encode("utf-8"))
    body = b"".join(parts)
    raw = qbt_request(
        "POST",
        "/api/v2/torrents/add",
        data=body,
        headers={"Content-Type": "multipart/form-data; boundary=" + boundary},
    )
    return raw.decode("utf-8", "replace")


def resolve_download(release):
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, headers, newurl):
            return None

    opener = urllib.request.build_opener(NoRedirect)
    try:
        with opener.open(release["downloadUrl"], timeout=60) as response:
            body = response.read()
            content_type = response.headers.get("Content-Type", "")
            if response.status == 200 and body and (
                "torrent" in content_type or body[:1] == b"d"
            ):
                return "torrent", body, release.get("title", "release") + ".torrent"
    except urllib.error.HTTPError as exc:
        if exc.code in (301, 302, 303, 307, 308):
            location = exc.headers.get("Location", "")
            if location.startswith("magnet:"):
                return "magnet", location, None
            if location:
                with urllib.request.urlopen(location, timeout=60) as response:
                    body = response.read()
                return "torrent", body, release.get("title", "release") + ".torrent"
        raise RuntimeError("download URL HTTP " + str(exc.code))
    raise RuntimeError("download URL returned no usable link")


def qbt_hash_from_result(raw, link_or_name):
    try:
        parsed = json.loads(raw)
        ids = parsed.get("added_torrent_ids") or []
        if ids:
            return ids[0]
    except Exception:
        pass
    match = re.search(r"btih:([0-9a-fA-F]{40})", link_or_name or "")
    if match:
        return match.group(1).lower()
    time.sleep(2)
    for torrent in qbt_torrents():
        if torrent.get("name") == link_or_name or release_titles_match(link_or_name, torrent.get("name", "")):
            return torrent.get("hash")
    return None


def qbt_delete_torrents(hashes, delete_files=True):
    hashes = sorted({str(item).lower() for item in hashes if item})
    if not hashes:
        return
    audit("qbt_delete hashes=%s delete_files=%s" % (",".join(hashes), delete_files))
    form = urllib.parse.urlencode(
        {
            "hashes": "|".join(hashes),
            "deleteFiles": "true" if delete_files else "false",
        }
    ).encode("utf-8")
    qbt_request(
        "POST",
        "/api/v2/torrents/delete",
        data=form,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
    )


# ---------------------------------------------------------------------------
# Release parsing and profile assessment
# ---------------------------------------------------------------------------


def custom_formats():
    global _RADARR_CUSTOM_FORMATS
    if _RADARR_CUSTOM_FORMATS is None:
        status, data = radarr_api("GET", "/api/v3/customformat")
        _RADARR_CUSTOM_FORMATS = data if status == 200 and isinstance(data, list) else []
    return _RADARR_CUSTOM_FORMATS


def quality_definitions():
    status, data = radarr_api("GET", "/api/v3/qualitydefinition")
    if status != 200 or not isinstance(data, list):
        return {}
    result = {}
    for item in data:
        quality = item.get("quality") or {}
        result[quality.get("name")] = item
    return result


def quality_profiles(kind):
    if kind == "radarr":
        status, data = radarr_api("GET", "/api/v3/qualityprofile")
    else:
        status, data = sonarr_api("GET", "/api/v3/qualityprofile")
    return data if status == 200 and isinstance(data, list) else []


def profile_metadata(kind, profile_name):
    profile = next((p for p in quality_profiles(kind) if p.get("name") == profile_name), None)
    return profile


def profile_key_from_id(kind, profile_id):
    reverse = {profile["name"]: key for key, profile in PROFILES.items()}
    for profile in quality_profiles(kind):
        if profile.get("id") == profile_id:
            return reverse.get(profile.get("name"))
    return None


def release_group(title):
    match = re.search(r"-([A-Za-z0-9][A-Za-z0-9._-]*?)(?:\[[^\]]*\])?(?:\.\w+)?$", title.strip())
    if match:
        return match.group(1).strip(" ._-")
    return ""


def parse_release(title):
    lower = title.lower()
    if re.search(r"\b(2160p|4k)\b", lower):
        resolution = "2160p"
    elif re.search(r"\b1080p\b", lower):
        resolution = "1080p"
    elif re.search(r"\b720p\b", lower):
        resolution = "720p"
    elif re.search(r"\b576p\b", lower):
        resolution = "576p"
    elif re.search(r"\b480p\b", lower):
        resolution = "480p"
    else:
        resolution = "unknown"

    if re.search(r"\b(remux|br-?disk|brdisk)\b", lower):
        source = "remux"
    elif re.search(r"\b(web-?dl|webdl|webrip|web\b|dsnp|amzn|nf\b|hmax|atvp)\b", lower):
        source = "web"
    elif re.search(r"\b(bluray|blu-ray|bdrip|brrip|bdmv)\b", lower):
        source = "bluray"
    elif re.search(r"\bhdtv\b", lower):
        source = "hdtv"
    elif re.search(r"\b(dvdrip|dvdscr|dvd)\b", lower):
        source = "dvd"
    else:
        source = "unknown"

    if resolution == "2160p":
        if source == "web":
            quality = "WEBDL-2160p"
        elif source == "bluray":
            quality = "Bluray-2160p"
        elif source == "remux":
            quality = "Remux-2160p"
        else:
            quality = "HDTV-2160p"
    elif resolution == "1080p":
        if source == "web":
            quality = "WEBRip-1080p" if "webrip" in lower else "WEBDL-1080p"
        elif source == "bluray":
            quality = "Bluray-1080p"
        elif source == "remux":
            quality = "Remux-1080p"
        elif source == "hdtv":
            quality = "HDTV-1080p"
        else:
            quality = "Unknown-1080p"
    elif resolution == "720p":
        if source == "web":
            quality = "WEBRip-720p" if "webrip" in lower else "WEBDL-720p"
        elif source == "bluray":
            quality = "Bluray-720p"
        elif source == "hdtv":
            quality = "HDTV-720p"
        else:
            quality = "Unknown-720p"
    else:
        quality = "SD"

    if "br-disk" in lower or "bdisк" in lower or source == "remux":
        quality = "Remux-2160p" if resolution == "2160p" else "BR-DISK" if "br-disk" in lower else quality

    return {"resolution": resolution, "source": source, "quality": quality, "group": release_group(title)}


def fr_lq_match(group):
    for cf in custom_formats():
        if cf.get("name") != "FR LQ":
            continue
        for spec in cf.get("specifications") or []:
            if spec.get("implementation") != "ReleaseGroupSpecification":
                continue
            for field in spec.get("fields") or []:
                pattern = field.get("value")
                if field.get("name") == "value" and pattern:
                    try:
                        if re.search(pattern, group, re.I):
                            return True
                    except re.error:
                        pass
    return False


def assess_release(title, profile_key, runtime=None, size=None, seeders=None, indexer=None):
    profile = PROFILES[profile_key]
    profile_name = profile["name"]
    kind = profile["kind"]
    parsed = parse_release(title)
    quality = parsed["quality"]
    resolution = parsed["resolution"]
    group = parsed["group"]
    notes = []
    bypass = []
    relaxed = []

    # Quality / resolution rules for the relaxed 1080p and manual 4K profiles.
    if kind == "1080":
        if resolution == "2160p":
            bypass.append("2160p is not allowed by " + profile_name)
        elif resolution == "1080p":
            if quality in ("Bluray-1080p", "WEBDL-1080p", "WEBRip-1080p"):
                notes.append("1080p quality allowed")
            else:
                bypass.append("Quality " + quality + " is not allowed by " + profile_name)
        elif resolution == "720p":
            if quality in ("Bluray-720p", "WEBDL-720p", "WEBRip-720p"):
                relaxed.append("720p fallback (1080p preferred)")
            else:
                bypass.append("Quality " + quality + " is not allowed by " + profile_name)
        else:
            bypass.append("Resolution/quality " + quality + " is not allowed by " + profile_name)
    else:
        if resolution == "2160p" and quality in ("Bluray-2160p", "WEBDL-2160p", "WEBRip-2160p"):
            notes.append("2160p quality allowed")
        elif resolution == "2160p":
            bypass.append("Quality " + quality + " is not allowed by " + profile_name)
        elif resolution in ("1080p", "720p"):
            bypass.append(resolution + " is not allowed by " + profile_name + " (2160p only)")
        else:
            bypass.append("Resolution/quality " + quality + " is not allowed by " + profile_name)

    # Language.
    has_fr = bool(FRENCH_MARKERS.search(title))
    has_vostfr = bool(VOSTFR_MARKERS.search(title))
    has_multi = bool(MULTI_MARKER.search(title))
    if profile_key.startswith("vf"):
        if has_vostfr and not has_fr:
            bypass.append("VOSTFR release (no French audio)")
        elif has_fr:
            notes.append("French audio marker detected")
        elif has_multi:
            bypass.append("MULTI without explicit French audio marker is ambiguous")
        else:
            bypass.append("French audio required by " + profile_name)
    else:
        if has_fr and not has_vostfr:
            bypass.append("French audio release does not match VOSTFR/original profile")
        elif has_vostfr:
            notes.append("VOSTFR marker detected")
        elif has_multi:
            relaxed.append("MULTI without explicit VOSTFR marker; Radarr language detection may vary")
        else:
            notes.append("Original-language release; French subtitles expected via Bazarr")

    # Known French low-quality groups.
    if group and fr_lq_match(group):
        bypass.append("Release group " + group + " is in FR LQ (-10000)")
    elif group:
        notes.append("Release group: " + group)

    # Codec restrictions.
    if resolution != "2160p" and re.search(r"[xh][ ._-]?265|\bHEVC\b", title, re.I):
        bypass.append("x265/HEVC HD is rejected by profile (-10000)")
    if re.search(r"\bAV1\b", title, re.I):
        bypass.append("AV1 is rejected by profile (-10000)")

    # Size threshold.
    if size is not None and runtime:
        definitions = quality_definitions()
        definition = definitions.get(quality)
        min_size = (definition or {}).get("minSize")
        if min_size:
            actual_rate = float(size) / (1024 * 1024) / float(runtime)
            if actual_rate < float(min_size):
                bypass.append(
                    "Size %.1f MB/min below profile minimum %.1f MB/min"
                    % (actual_rate, float(min_size))
                )
            else:
                notes.append("Size above profile minimum")

    # Seeders.
    if seeders is not None:
        if int(seeders) < 1:
            bypass.append("No seeders (Radarr minimum is 1)")
        else:
            notes.append(str(seeders) + " seeders")

    if bypass:
        verdict = "BYPASS REQUIRED"
    elif relaxed:
        verdict = "PROFILE RELAXED"
    else:
        verdict = "MATCHES PROFILE"

    return {
        "verdict": verdict,
        "notes": notes,
        "relaxed": relaxed,
        "bypass": bypass,
        "parsed": parsed,
        "profile_name": profile_name,
    }


# ---------------------------------------------------------------------------
# Prowlarr search and localized title variants
# ---------------------------------------------------------------------------


def is_latin_text(text):
    for char in text:
        if char.isalpha():
            try:
                if "LATIN" not in unicodedata.name(char):
                    return False
            except ValueError:
                return False
    return True


def roman_arabic_variants(text):
    variants = {text}
    romanized = re.sub(
        r"\b(II|III|IV|V|VI|VII|VIII|IX|X)\b",
        lambda m: ROMAN_TO_ARABIC.get(m.group(1).upper(), m.group(1)),
        text,
    )
    variants.add(romanized)
    arabized = re.sub(
        r"\b(2|3|4|5|6|7|8|9|10)\b",
        lambda m: ARABIC_TO_ROMAN.get(m.group(1), m.group(1)),
        text,
    )
    variants.add(arabized)
    return variants


def title_variants(titles, limit=8):
    bases = []
    for title in titles:
        if not title:
            continue
        title = re.sub(r"\s+", " ", str(title)).strip()
        if not title or not is_latin_text(title):
            continue
        if title.casefold() not in {x.casefold() for x in bases}:
            bases.append(title)
        if len(bases) >= limit:
            break
    variants = []
    for base in bases:
        for variant in sorted(roman_arabic_variants(base), key=lambda x: (x != base, x)):
            if variant.casefold() not in {v.casefold() for v in variants}:
                variants.append(variant)
    return variants[: limit * 2]


def series_titles(item):
    titles = [item.get("title"), item.get("originalTitle")]
    for alt in item.get("alternateTitles") or []:
        titles.append(alt.get("title"))
    return titles


def prowlarr_enabled_indexers():
    status, data = prowlarr_api("/api/v1/indexer")
    if status != 200 or not isinstance(data, list):
        return []
    return [i for i in data if i.get("enable")]


def prowlarr_search(query, categories, indexer_ids=None):
    params = [("query", query), ("type", "search"), ("categories", categories)]
    if indexer_ids:
        for indexer_id in indexer_ids:
            params.append(("indexerIds", str(indexer_id)))
    url = PROWLARR_URL + "/api/v1/search?" + urllib.parse.urlencode(params)
    status, data = http_json("GET", url, {"X-Api-Key": PROWLARR_API_KEY, "Accept": "application/json"}, None, 120)
    if status == 200 and isinstance(data, list):
        return data
    log("prowlarr search failed: HTTP " + str(status) + " " + str(data)[:200])
    return []


def release_matches_media(title, media_type, arr_item, season=None):
    if media_type == "movie":
        names = [arr_item.get("title"), arr_item.get("originalTitle")]
        for alt in arr_item.get("alternateTitles") or []:
            names.append(alt.get("title"))
        variants = title_variants(names, 12)
        release_sets = title_token_sets(title)
        matched = False
        for variant in variants:
            variant_sets = title_token_sets(variant)
            for wanted in variant_sets:
                if any(wanted.issubset(release_tokens) for release_tokens in release_sets):
                    matched = True
                    break
            if matched:
                break
        if not matched:
            return False
        target_year = str(arr_item.get("year") or "")
        if target_year:
            years = re.findall(r"\b(19\d{2}|20\d{2})\b", title)
            if years and target_year not in years:
                return False
        return True

    if season is not None:
        if not re.search(r"(\bS0?%d\b|\bSeason[ ._-]?%d\b)" % (season, season), title, re.I):
            return False
    names = series_titles(arr_item)
    variants = title_variants(names, 10)
    release_sets = title_token_sets(title)
    for variant in variants:
        for wanted in title_token_sets(variant):
            if any(wanted.issubset(release_tokens) for release_tokens in release_sets):
                return True
    return False


def find_candidates(media_type, arr_item, profile_key, season=None):
    if media_type == "movie":
        titles = [arr_item.get("title"), arr_item.get("originalTitle")]
        for alt in arr_item.get("alternateTitles") or []:
            titles.append(alt.get("title"))
        base_variants = title_variants(titles, 6)
        queries = base_variants
        categories = "2000"
        runtime = arr_item.get("runtime")
        indexer_ids = [i["id"] for i in prowlarr_enabled_indexers()]
    else:
        base_variants = title_variants(series_titles(arr_item), 5)
        queries = []
        for variant in base_variants:
            queries.append(variant + " S%02d" % season)
            queries.append(variant + " Season " + str(season))
        categories = "5000"
        runtime = None
        indexer_ids = [i["id"] for i in prowlarr_enabled_indexers()]

    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as executor:
        futures = [
            executor.submit(prowlarr_search, query, categories, indexer_ids)
            for query in queries
        ]
        for future in concurrent.futures.as_completed(futures):
            try:
                results.extend(future.result())
            except Exception as exc:
                log("localized search error: " + str(exc))

    unique = {}
    for release in results:
        if release.get("protocol") not in (None, "torrent"):
            continue
        title = str(release.get("title") or "")
        if not title:
            continue
        if not release_matches_media(title, media_type, arr_item, season):
            continue
        key = (title.casefold(), release.get("indexerId"))
        unique[key] = release
    candidates = []
    profile_kind = PROFILES[profile_key]["kind"]
    for release in unique.values():
        title = release.get("title", "")
        parsed = parse_release(title)
        resolution = parsed["resolution"]
        if profile_kind == "1080" and resolution not in ("1080p", "720p"):
            continue
        if profile_kind == "4k" and resolution != "2160p":
            continue
        if profile_key.startswith("vf") and not (
            FRENCH_MARKERS.search(title) or MULTI_MARKER.search(title)
        ):
            continue
        assessment = assess_release(
            title,
            profile_key,
            runtime=runtime,
            size=release.get("size"),
            seeders=release.get("seeders"),
            indexer=release.get("indexer"),
        )
        if profile_key.startswith("vf"):
            language_rank = 0 if FRENCH_MARKERS.search(title) else 1
        else:
            if VOSTFR_MARKERS.search(title):
                language_rank = 0
            elif FRENCH_MARKERS.search(title) and not VOSTFR_MARKERS.search(title):
                language_rank = 3
            else:
                language_rank = 1
        quality_fit = 0 if resolution == "1080p" else 1
        candidates.append((release, assessment, language_rank, quality_fit))
    priority = {"MATCHES PROFILE": 0, "PROFILE RELAXED": 1, "BYPASS REQUIRED": 2}
    candidates.sort(
        key=lambda item: (
            priority.get(item[1]["verdict"], 3),
            item[2],
            item[3],
            -(item[0].get("seeders") or 0),
            item[0].get("size") or 0,
        )
    )
    return [(release, assessment) for release, assessment, _, _ in candidates[:8]]


def candidate_card(release, assessment):
    rel = assessment["parsed"]
    size_gb = round(float(release.get("size") or 0) / (1024 ** 3), 2)
    lines = [
        release.get("title", ""),
        "Indexer: %s | Quality: %s | Size: %.2f GB | Seeders: %s"
        % (release.get("indexer"), rel.get("quality"), size_gb, release.get("seeders")),
        "Verdict: " + assessment["verdict"] + " (profile: " + assessment["profile_name"] + ")",
    ]
    for note in assessment["notes"]:
        lines.append("[OK] " + note)
    for note in assessment["relaxed"]:
        lines.append("[RELAXED] " + note)
    for note in assessment["bypass"]:
        lines.append("[BYPASS] " + note)
    return "\n".join(lines)


def release_years(text):
    return {int(year) for year in re.findall(r"(?<!\d)(19\d{2}|20\d{2})(?!\d)", str(text or ""))}


def torrent_matches_media(torrent_name, arr_item, media_type):
    release_tokens = set(re.findall(r"[a-z0-9]+", str(torrent_name or "").lower()))
    if media_type == "movie":
        target_year = arr_item.get("year")
        years = release_years(torrent_name)
        if target_year and years and int(target_year) not in years:
            return False
        names = [arr_item.get("title"), arr_item.get("originalTitle")]
        for alt in arr_item.get("alternateTitles") or []:
            names.append(alt.get("title"))
        for variant in title_variants(names, 8):
            for wanted in title_token_sets(variant):
                if wanted and wanted.issubset(release_tokens):
                    return True
        return False
    names = series_titles(arr_item)
    for variant in title_variants(names, 6):
        for wanted in title_token_sets(variant):
            wanted = {word for word in wanted if len(word) > 1 or word.isdigit()}
            if wanted and wanted.issubset(release_tokens):
                return True
    return False


# ---------------------------------------------------------------------------
# Command handlers
# ---------------------------------------------------------------------------


def help_text():
    lines = [
        "Homelab media bot commands:\n\n"
        "/request <title> [profile] [seasons] - search Seerr/TMDB, choose result and confirm a Seerr request.\n"
        "  Profiles: vostfr (default), vf, vostfr4k, vf4k. French original movies/series default to vf. Series seasons: e.g. 1,2 or all.\n"
        "/status [title] - show Seerr, Radarr/Sonarr, qBittorrent and Jellyfin status.\n"
        "/find <title> [profile] [season] - localized Prowlarr fallback after a Seerr /request; shows MATCHES PROFILE / PROFILE RELAXED / BYPASS REQUIRED.\n"
        "/diagnose <title> - show Radarr/Sonarr release search rejection reasons.\n"
        "/confirm / /cancel - confirm or cancel the current pending action.\n"
        "/cancel <title> - cancel an active Seerr request and remove its downloads/Arr entry after confirmation.\n"
        "/help - this help.\n\n"
        "Commands and replies are in English. Only the configured chat ID is allowed."
    ]
    if READ_ONLY:
        lines.append("Read-only mode is enabled: mutating actions are blocked.")
    return "\n".join(lines)


def parse_request_args(text):
    tokens = shlex.split(text)
    profile_key = None
    seasons_spec = None
    if tokens and tokens[-1].lower() in PROFILE_ALIASES:
        profile_key = PROFILE_ALIASES[tokens.pop().lower()]
    elif tokens and re.fullmatch(r"(all|\d+(,\d+)*)", tokens[-1], re.I):
        candidate = tokens[-1]
        if len(tokens) >= 2 and tokens[-2].lower() in PROFILE_ALIASES:
            seasons_spec = candidate.lower()
            tokens.pop()
            profile_key = PROFILE_ALIASES[tokens.pop().lower()]
    title = " ".join(tokens).strip()
    return title, profile_key, seasons_spec


def resolve_find_target(args):
    tokens = shlex.split(args)
    profile_key = None
    if len(tokens) >= 2 and tokens[-1].isdigit() and tokens[-2].lower() in PROFILE_ALIASES:
        profile_key = PROFILE_ALIASES[tokens.pop(-2).lower()]
    elif tokens and tokens[-1].lower() in PROFILE_ALIASES:
        profile_key = PROFILE_ALIASES[tokens.pop().lower()]
    query = " ".join(tokens).strip()
    season = None
    results = rank_seerr_results(query, seerr_search(query)) if query else []
    if not results and tokens and (tokens[-1].isdigit() or tokens[-1].lower() == "all"):
        season_token = tokens.pop()
        query = " ".join(tokens).strip()
        results = rank_seerr_results(query, seerr_search(query))
        if season_token.isdigit():
            season = int(season_token)
        if not results:
            return query, profile_key, season, results
    if results and results[0].get("mediaType") == "tv":
        if tokens and tokens[-1].lower() == "all":
            tokens.pop()
            query = " ".join(tokens).strip()
            results = rank_seerr_results(query, seerr_search(query))
        elif tokens and tokens[-1].isdigit():
            season = int(tokens.pop())
            query = " ".join(tokens).strip()
            results = rank_seerr_results(query, seerr_search(query))
    return query, profile_key, season, results


def cmd_help(chat_id, args):
    send_message(help_text())


def send_media_search(query, chat_id, profile_key, seasons_spec):
    results = rank_seerr_results(query, seerr_search(query))
    if not results:
        send_message("No Seerr/TMDB result for: " + query)
        return
    results = results[:5]
    pid = new_pending(
        chat_id,
        "request_search",
        query=query,
        results=results,
        profile=profile_key,
        seasons_spec=seasons_spec,
    )
    lines = ["Search results for: " + query, ""]
    rows = []
    for index, result in enumerate(results):
        title = result.get("title") if result.get("mediaType") == "movie" else result.get("name")
        date = result.get("releaseDate") if result.get("mediaType") == "movie" else result.get("firstAirDate")
        year = (date or "")[:4]
        kind = "movie" if result.get("mediaType") == "movie" else "series"
        lines.append("%d. [%s] %s (%s) — TMDB %s" % (index + 1, kind, title, year or "?", result.get("id")))
        rows.append([button("%d. %s (%s)" % (index + 1, title[:35], year or "?"), "p:reqpick:%s:%d" % (pid, index))])
    rows.append([button("Cancel", "p:cancel:%s" % pid)])
    send_message("\n".join(lines), buttons(rows))


def profile_keyboard(pid):
    return buttons(
        [
            [button("VOSTFR 1080p", "p:prof:%s:vostfr" % pid), button("VF 1080p", "p:prof:%s:vf" % pid)],
            [button("VOSTFR 4K", "p:prof:%s:vostfr4k" % pid), button("VF 4K", "p:prof:%s:vf4k" % pid)],
            [button("Cancel", "p:cancel:%s" % pid)],
        ]
    )


def ask_profile_or_continue(pid, chat_id):
    pending = PENDING[pid]
    if pending.get("profile"):
        continue_request_after_profile(pid, chat_id)
    else:
        send_message("Choose a quality profile:", profile_keyboard(pid))


def continue_request_after_profile(pid, chat_id):
    pending = PENDING[pid]
    result = pending["results"][pending["selected"]]
    media_type = result.get("mediaType")
    if media_type == "movie":
        title = result.get("title")
        year = (result.get("releaseDate") or "")[:4]
        pending["kind"] = "request_confirm"
        pending["media_type"] = "movie"
        pending["tmdb_id"] = result.get("id")
        pending["display_title"] = title
        pending["year"] = year
        profile_note = " (default for French original)" if pending.get("auto_profile") else ""
        text = (
            "Confirm Seerr request?\n\n"
            "Movie: %s (%s)\nTMDB: %s\nProfile: %s%s\n\nPress Confirm request to send it to Seerr."
            % (title, year, result.get("id"), PROFILES[pending["profile"]]["name"], profile_note)
        )
        send_message(
            text,
            buttons(
                [
                    [button("Confirm request", "p:reqok:%s" % pid), button("Cancel", "p:cancel:%s" % pid)]
                ]
            ),
        )
        return

    # Series: fetch seasons and existing requests.
    tmdb_id = result.get("id")
    details = seerr_tv_details(tmdb_id)
    seasons = []
    if details:
        seasons = [
            s.get("seasonNumber")
            for s in details.get("seasons", [])
            if isinstance(s.get("seasonNumber"), int) and s.get("seasonNumber") > 0
        ]
    if not seasons:
        seasons = [1]
    existing_requests = request_matches(seerr_requests(), "tv", tmdb_id)
    existing_seasons = set()
    for req in existing_requests:
        for season in req.get("seasons") or []:
            if isinstance(season, dict) and isinstance(season.get("seasonNumber"), int):
                existing_seasons.add(season["seasonNumber"])
    available = set()
    missing = [s for s in seasons if s not in existing_seasons]
    requested = pending.get("seasons_spec")
    if requested:
        if requested == "all":
            selected = set(missing or seasons)
        else:
            selected = {int(x) for x in requested.split(",") if x.isdigit()}
            selected = {s for s in selected if s in seasons}
        if not selected:
            send_message("No valid seasons selected; available seasons: " + ",".join(map(str, seasons)))
            PENDING.pop(pid, None)
            return
    else:
        selected = set(missing or seasons)
    pending["kind"] = "season_select"
    pending["media_type"] = "tv"
    pending["tmdb_id"] = tmdb_id
    pending["display_title"] = result.get("name")
    pending["year"] = (result.get("firstAirDate") or "")[:4]
    pending["seasons"] = seasons
    pending["existing_seasons"] = sorted(existing_seasons)
    pending["selected_seasons"] = sorted(selected)
    pending["existing_media_status"] = max(
        [((m.get("media") or {}).get("status") or 0) for m in existing_requests] or [0]
    )
    show_season_selection(pid, chat_id, edit_message_id=None)


def season_selection_text(pending):
    lines = [
        "Choose seasons for %s (%s)" % (pending.get("display_title"), pending.get("year") or "?"),
        "Profile: "
        + PROFILES[pending["profile"]]["name"]
        + (" (default for French original)" if pending.get("auto_profile") else ""),
        "TMDB: " + str(pending.get("tmdb_id")),
        "",
    ]
    existing = pending.get("existing_seasons") or []
    if existing:
        lines.append("Already requested/completed seasons: " + ", ".join("S%d" % s for s in existing))
    if pending.get("existing_media_status"):
        lines.append("Existing Seerr media status: " + MEDIA_STATUS.get(pending["existing_media_status"], str(pending["existing_media_status"])))
    if existing:
        lines.append("")
    for season in pending["seasons"]:
        mark = "x" if season in pending["selected_seasons"] else " "
        state = " [already requested]" if season in existing else ""
        lines.append("[%s] Season %d%s" % (mark, season, state))
    lines.append("")
    lines.append("Selected: " + (", ".join("S%d" % s for s in pending["selected_seasons"]) or "none"))
    return "\n".join(lines)


def season_selection_keyboard(pid, pending):
    rows = []
    row = []
    for season in pending["seasons"]:
        label = ("✓ " if season in pending["selected_seasons"] else "") + "S%d" % season
        row.append(button(label, "p:sstog:%s:%d" % (pid, season)))
        if len(row) == 4:
            rows.append(row)
            row = []
    if row:
        rows.append(row)
    rows.append(
        [
            button("All missing", "p:ssall:%s" % pid),
            button("Confirm request", "p:reqok:%s" % pid),
        ]
    )
    rows.append([button("Cancel", "p:cancel:%s" % pid)])
    return buttons(rows)


def show_season_selection(pid, chat_id, edit_message_id=None, fallback_message_id=None):
    pending = PENDING.get(pid)
    if not pending:
        return
    text = season_selection_text(pending)
    markup = season_selection_keyboard(pid, pending)
    if not DRY_RUN:
        message_id = edit_message_id or fallback_message_id or pending.get("message_id")
        if message_id:
            edit_message(chat_id, message_id, text, markup)
            return
    message = send_message(text, markup)
    if not DRY_RUN and isinstance(message, dict):
        pending["message_id"] = message.get("message_id")


def cmd_request(chat_id, args):
    if not args.strip():
        send_message("Usage: /request <title> [profile] [seasons]")
        return
    title, profile_key, seasons_spec = parse_request_args(args)
    if not title:
        send_message("Usage: /request <title> [profile] [seasons]")
        return
    send_media_search(title, chat_id, profile_key, seasons_spec)


def find_hint(display_title, profile_key, media_type):
    command = "/find %s %s" % (display_title, profile_key)
    if media_type == "tv":
        command += " <season>"
    return (
        "Hint: if Radarr/Sonarr downloads no release, run /status %s or %s "
        "to search localized releases and grab manually."
        % (display_title, command)
    )


def create_seerr_request(pid, chat_id):
    pending = PENDING.pop(pid, None)
    if not pending:
        send_message("Request expired; start again with /request.")
        return
    if READ_ONLY:
        PENDING[pid] = pending
        send_message("Read-only mode: Seerr request creation is disabled.")
        return
    media_type = pending["media_type"]
    tmdb_id = pending["tmdb_id"]
    profile_name = PROFILES[pending["profile"]]["name"]
    existing = request_matches(seerr_requests(), media_type, tmdb_id)
    if existing:
        lines = ["This title is already requested in Seerr:"]
        for req in existing:
            media = req.get("media") or {}
            lines.append(
                "- request #%s: %s, media: %s"
                % (
                    req.get("id"),
                    REQUEST_STATUS.get(req.get("status"), str(req.get("status"))),
                    MEDIA_STATUS.get(media.get("status"), str(media.get("status"))),
                )
            )
        lines.append("")
        lines.append(find_hint(pending.get("display_title"), pending["profile"], media_type))
        send_message("\n".join(lines))
        return
    kind = "radarr" if media_type == "movie" else "sonarr"
    server_id, profile_id = seerr_profile_id(kind, profile_name)
    if profile_id is None:
        send_message("Profile not found in Seerr: " + profile_name)
        return
    payload = {
        "mediaType": media_type,
        "mediaId": tmdb_id,
        "profileId": profile_id,
        "is4k": False,
    }
    if server_id is not None:
        payload["serverId"] = server_id
    if media_type == "tv":
        payload["seasons"] = pending.get("selected_seasons") or "all"
    audit(
        "create_request chat=%s tmdb=%s type=%s profile=%s seasons=%s"
        % (
            chat_id,
            tmdb_id,
            media_type,
            profile_name,
            payload.get("seasons") if media_type == "tv" else None,
        )
    )
    status, data = seerr_api("POST", "/api/v1/request", payload)
    if status in (200, 201):
        req_id = data.get("id") if isinstance(data, dict) else "?"
        audit("create_request_done chat=%s request_id=%s tmdb=%s" % (chat_id, req_id, tmdb_id))
        text = "Seerr request created: #%s — %s — %s" % (
            req_id,
            pending.get("display_title"),
            profile_name,
        )
        if media_type == "tv":
            text += "\nSeasons: " + ", ".join("S%d" % s for s in (payload["seasons"] or []))
        text += "\n\n" + find_hint(pending.get("display_title"), pending["profile"], media_type)
        send_message(text)
    else:
        message = data.get("message") if isinstance(data, dict) else str(data)
        send_message("Seerr request failed (HTTP %s): %s" % (status, message))


def cmd_status(chat_id, args):
    query = args.strip()
    if not query:
        lines = ["Recent Seerr requests:"]
        requests = seerr_requests()[:5]
        if not requests:
            lines.append("(none)")
        for req in requests:
            media = req.get("media") or {}
            lines.append(
                "#%s %s: request=%s media=%s tmdb=%s"
                % (
                    req.get("id"),
                    req.get("type"),
                    REQUEST_STATUS.get(req.get("status"), str(req.get("status"))),
                    MEDIA_STATUS.get(media.get("status"), str(media.get("status"))),
                    media.get("tmdbId"),
                )
            )
        lines.append("")
        lines.append("Active qBittorrent torrents:")
        active = [t for t in qbt_torrents() if float(t.get("progress") or 0) < 1 or t.get("dlspeed", 0)]
        if not active:
            lines.append("(none)")
        for torrent in active[:5]:
            lines.append(
                "- %s: %s"
                % (
                    torrent.get("name"),
                    qbt_progress_text(torrent),
                )
            )
        send_message("\n".join(lines))
        return
    results = rank_seerr_results(query, seerr_search(query))
    if not results:
        send_message("No Seerr/TMDB result for: " + query)
        return
    result = results[0]
    media_type = result.get("mediaType")
    tmdb_id = result.get("id")
    title = result.get("title") if media_type == "movie" else result.get("name")
    year = ((result.get("releaseDate") if media_type == "movie" else result.get("firstAirDate")) or "")[:4]
    lines = ["%s (%s) — %s — TMDB %s" % (title, year or "?", media_type, tmdb_id)]
    reqs = request_matches(seerr_requests(), media_type, tmdb_id)
    if reqs:
        for req in reqs:
            media = req.get("media") or {}
            lines.append(
                "Seerr request #%s: %s | media: %s | profile: %s"
                % (
                    req.get("id"),
                    REQUEST_STATUS.get(req.get("status"), str(req.get("status"))),
                    MEDIA_STATUS.get(media.get("status"), str(media.get("status"))),
                    req.get("profileId"),
                )
            )
            if media_type == "tv" and req.get("seasons"):
                lines.append(
                    "  seasons: "
                    + ", ".join("S%s" % (s.get("seasonNumber") if isinstance(s, dict) else s) for s in req.get("seasons") or [])
                )
    else:
        lines.append("Seerr: no request found")
    arr_item = resolve_media(result)
    queue_matches = 0
    matching_torrents = []
    bot_grabs = 0
    media_missing = False
    if arr_item is None:
        lines.append("Radarr/Sonarr: media not present yet")
    else:
        if media_type == "movie":
            media_missing = not bool(arr_item.get("hasFile"))
            lines.append(
                "Radarr: id=%s profileId=%s hasFile=%s path=%s"
                % (arr_item.get("id"), arr_item.get("qualityProfileId"), arr_item.get("hasFile"), arr_item.get("path"))
            )
            if arr_item.get("movieFile"):
                movie_file = arr_item["movieFile"]
                lines.append(
                    "Radarr file: %s (%s)"
                    % (
                        movie_file.get("path"),
                        ((movie_file.get("quality") or {}).get("quality") or {}).get("name"),
                    )
                )
        else:
            stats = arr_item.get("statistics") or {}
            episode_files = stats.get("episodeFileCount") or 0
            episode_count = stats.get("episodeCount") or 0
            media_missing = bool(episode_count and episode_files < episode_count)
            lines.append(
                "Sonarr: id=%s profileId=%s seasons=%s episodeFiles=%s/%s"
                % (
                    arr_item.get("id"),
                    arr_item.get("qualityProfileId"),
                    len(arr_item.get("seasons") or []),
                    stats.get("episodeFileCount", "?"),
                    stats.get("episodeCount", "?"),
                )
            )
        if arr_imported(media_type, tmdb_id):
            if media_type == "movie":
                lines.append("Availability: available in Seerr/Jellyfin (Radarr imported the file).")
            else:
                lines.append("Availability: imported episodes present (Sonarr has files).")
        if media_type == "movie":
            code, queue = radarr_api("GET", "/api/v3/queue?pageSize=50")
        else:
            code, queue = sonarr_api("GET", "/api/v3/queue?pageSize=50")
        if code == 200 and isinstance(queue, dict):
            for entry in queue.get("records", []):
                linked = entry.get("movieId") if media_type == "movie" else entry.get("seriesId")
                if linked == arr_item.get("id"):
                    queue_matches += 1
                    lines.append(
                        "Arr queue: %s — %s %s ETA %s"
                        % (
                            entry.get("title"),
                            entry.get("status"),
                            entry.get("trackedDownloadState"),
                            entry.get("timeleft"),
                        )
                    )
    for torrent in qbt_torrents():
        if torrent_matches_media(torrent.get("name", ""), arr_item, media_type) if arr_item else False:
            matching_torrents.append(torrent)
            lines.append(
                "qBittorrent: %s — %s"
                % (
                    torrent.get("name"),
                    qbt_progress_text(torrent),
                )
            )
    for hash_id, grab in (STATE.get("pending_grabs") or {}).items():
        if grab.get("tmdb_id") == tmdb_id:
            bot_grabs += 1
            lines.append("Bot grab pending: %s (%s)" % (grab.get("release_title"), hash_id[:8]))
    if (
        arr_item is not None
        and media_missing
        and queue_matches == 0
        and not matching_torrents
        and bot_grabs == 0
    ):
        kind = "radarr" if media_type == "movie" else "sonarr"
        profile_key = profile_key_from_id(kind, arr_item.get("qualityProfileId")) or "vostfr"
        find_command = "/find %s %s" % (arr_item.get("title"), profile_key)
        if media_type == "tv":
            find_command += " <season>"
        lines.append(
            "Hint: no release/download found. Try %s to search localized releases and grab manually."
            % find_command
        )
    send_message("\n".join(lines))


def cmd_find(chat_id, args):
    if not args.strip():
        send_message("Usage: /find <title> [profile] [season]")
        return
    query, profile_key, season, results = resolve_find_target(args)
    if not query:
        send_message("Usage: /find <title> [profile] [season]")
        return
    results = rank_seerr_results(query, results)
    if not results:
        send_message("No Seerr/TMDB result for: " + query)
        return
    result = results[0]
    media_type = result.get("mediaType")
    tmdb_id = result.get("id")
    if media_type == "tv" and season is None:
        tokens = query.split()
        if tokens and tokens[-1].lower() == "all":
            send_message("Please specify a season number for series /find, e.g. /find The Bear vf 1")
            return
        if tokens and tokens[-1].isdigit():
            season = int(tokens.pop())
            query = " ".join(tokens)
        if season is None:
            send_message("Please specify a season number for series /find, e.g. /find The Bear vf 1")
            return
    existing_requests = request_matches(seerr_requests(), media_type, tmdb_id)
    if not existing_requests:
        send_message(
            "No Seerr request found for this title. Use /request first; "
            "/find is only the localized fallback once Seerr tracks the request."
        )
        return
    if media_type == "tv":
        requested_seasons = set()
        for req in existing_requests:
            for season_entry in req.get("seasons") or []:
                number = season_entry.get("seasonNumber") if isinstance(season_entry, dict) else season_entry
                if isinstance(number, int):
                    requested_seasons.add(number)
        if requested_seasons and season not in requested_seasons:
            send_message(
                "Season %d is not requested in Seerr. Use /request first to request that season."
                % season
            )
            return
    arr_item = resolve_media(result)
    if arr_item is None:
        send_message(
            "The Seerr request exists, but no Radarr/Sonarr entry is present yet. "
            "Wait for approval/addition or check /status."
        )
        return
    kind = "radarr" if media_type == "movie" else "sonarr"
    if profile_key is None:
        profile_key = profile_key_from_id(kind, arr_item.get("qualityProfileId"))
    chosen_profile = profile_key or default_profile_key(result)
    if media_type == "movie" and arr_imported(media_type, tmdb_id):
        send_message(
            "Already available: %s was imported by Radarr and is available in Seerr/Jellyfin. "
            "No manual /find grab is needed." % (result.get("title") or result.get("name"))
        )
        return
    if media_type == "movie" and arr_queue_count(media_type, arr_item.get("id")) > 0:
        send_message(
            "Radarr is already handling %s (active queue entry). Use /status; "
            "no manual /find grab is needed while it downloads."
            % (result.get("title") or result.get("name"))
        )
        return
    send_message("Searching Prowlarr with localized titles for %s — profile %s%s..." % (
        result.get("title") or result.get("name"),
        PROFILES[chosen_profile]["name"],
        (" — season " + str(season)) if season is not None else "",
    ))
    candidates = find_candidates(media_type, arr_item, chosen_profile, season=season)
    if not candidates:
        send_message("No localized Prowlarr releases found for this title/profile.")
        return
    pid = new_pending(
        chat_id,
        "find_results",
        media_type=media_type,
        tmdb_id=tmdb_id,
        arr_id=arr_item.get("id"),
        title=result.get("title") or result.get("name"),
        year=((result.get("releaseDate") if media_type == "movie" else result.get("firstAirDate")) or "")[:4],
        profile=chosen_profile,
        season=season,
        candidates=candidates[:5],
    )
    existing_torrents = qbt_torrents()
    lines = [
        "%s (%s) — profile %s%s"
        % (
            result.get("title") or result.get("name"),
            ((result.get("releaseDate") if media_type == "movie" else result.get("firstAirDate")) or "")[:4],
            PROFILES[chosen_profile]["name"],
            (" — season " + str(season)) if season is not None else "",
        ),
        "",
    ]
    rows = []
    for index, (release, assessment) in enumerate(candidates[:5]):
        rel = assessment["parsed"]
        size_gb = round(float(release.get("size") or 0) / (1024 ** 3), 2)
        existing = find_existing_torrent(release, existing_torrents)
        lines.append(
            "%d. %s\n   %s | %s | %.2f GB | seeders %s%s"
            % (
                index + 1,
                release.get("title"),
                release.get("indexer"),
                rel.get("quality"),
                size_gb,
                release.get("seeders"),
                " | already in qBittorrent" if existing else "",
            )
        )
        lines.append("   Verdict: " + assessment["verdict"])
        for note in assessment["bypass"]:
            lines.append("   [BYPASS] " + note)
        for note in assessment["relaxed"]:
            lines.append("   [RELAXED] " + note)
        rows.append([button("Select %d" % (index + 1), "p:fsel:%s:%d" % (pid, index))])
    rows.append([button("Cancel", "p:cancel:%s" % pid)])
    send_message("\n".join(lines), buttons(rows))


def cmd_diagnose(chat_id, args):
    query = args.strip()
    if not query:
        send_message("Usage: /diagnose <title>")
        return
    results = rank_seerr_results(query, seerr_search(query))
    if not results:
        send_message("No Seerr/TMDB result for: " + query)
        return
    result = results[0]
    media_type = result.get("mediaType")
    tmdb_id = result.get("id")
    arr_item = resolve_media(result)
    if arr_item is None:
        send_message("No existing Radarr/Sonarr entry found. Use /request first.")
        return
    if media_type == "movie":
        status, releases = radarr_api(
            "GET", "/api/v3/release?movieId=" + str(arr_item["id"]), timeout=180
        )
    else:
        status, releases = sonarr_api(
            "GET", "/api/v3/release?seriesId=" + str(arr_item["id"]), timeout=180
        )
    if status != 200 or not isinstance(releases, list):
        send_message("Release search failed (HTTP %s)." % status)
        return
    lines = ["Diagnosis for %s — profile id %s" % (arr_item.get("title"), arr_item.get("qualityProfileId"))]
    lines.append("Releases: %s | approved: %s" % (
        len(releases),
        sum(1 for r in releases if not r.get("rejected")),
    ))
    reasons = {}
    for release in releases:
        for reason in release.get("rejections") or []:
            key = str(reason)[:150]
            reasons[key] = reasons.get(key, 0) + 1
    lines.append("Top rejection reasons:")
    for reason, count in sorted(reasons.items(), key=lambda x: -x[1])[:8]:
        lines.append("  %s × %s" % (count, reason))
    lines.append("French/multi candidates:")
    found = False
    for release in releases:
        title = str(release.get("title") or "")
        if re.search(r"(french|vff|vf2|vfq|truefrench|multi|vostfr)", title, re.I):
            found = True
            lines.append("  - " + title)
            lines.append("    rejected=%s score=%s" % (bool(release.get("rejected")), release.get("customFormatScore")))
            for reason in (release.get("rejections") or [])[:3]:
                lines.append("    " + str(reason))
    if not found:
        lines.append("  (none)")
    send_message("\n".join(lines))


def cmd_confirm(chat_id, args):
    pid = LAST_PENDING.get(chat_id)
    pending = PENDING.get(pid) if pid else None
    if not pending:
        send_message("No pending action to confirm.")
        return
    if pending["kind"] == "request_confirm":
        create_seerr_request(pid, chat_id)
    elif pending["kind"] == "season_select":
        pending["selected_seasons"] = sorted(pending.get("selected_seasons") or [])
        create_seerr_request(pid, chat_id)
    elif pending["kind"] == "grab_confirm":
        grab_candidate(pid, chat_id)
    else:
        send_message("No confirmable action pending.")


def seerr_request_seasons(request):
    seasons = set()
    for entry in (request or {}).get("seasons") or []:
        number = entry.get("seasonNumber") if isinstance(entry, dict) else entry
        if isinstance(number, int):
            seasons.add(number)
    return seasons


def torrent_season_numbers(name):
    seasons = set()
    text = str(name or "")
    for match in re.finditer(r"\bS(\d{1,2})(?:E\d{1,3})?\b", text, re.I):
        seasons.add(int(match.group(1)))
    for match in re.finditer(r"\bSeason[ ._-]?(\d{1,2})\b", text, re.I):
        seasons.add(int(match.group(1)))
    for match in re.finditer(r"\b(\d{1,2})x\d{2}\b", text, re.I):
        seasons.add(int(match.group(1)))
    return seasons


def arr_queue_records(media_type):
    if media_type == "movie":
        status, queue = radarr_api("GET", "/api/v3/queue?pageSize=200")
    else:
        status, queue = sonarr_api("GET", "/api/v3/queue?pageSize=200")
    if status == 200 and isinstance(queue, dict):
        return queue.get("records") or []
    return []


def queue_record_season(record):
    for key in ("seasonNumber",):
        value = record.get(key)
        if isinstance(value, int):
            return value
    episode = record.get("episode")
    if isinstance(episode, dict) and isinstance(episode.get("seasonNumber"), int):
        return episode.get("seasonNumber")
    seasons = torrent_season_numbers(record.get("title") or record.get("sourceTitle") or "")
    if len(seasons) == 1:
        return next(iter(seasons))
    return None


def cancel_related_torrents(media_type, tmdb_id, arr_item, seasons):
    torrents = qbt_torrents()
    by_hash = {}
    for torrent in torrents:
        torrent_hash = str(torrent.get("hash") or "").lower()
        if torrent_hash:
            by_hash[torrent_hash] = torrent
    matched = set()
    queue_ids = []
    expected_category = "radarr" if media_type == "movie" else "sonarr"
    if arr_item:
        field = "movieId" if media_type == "movie" else "seriesId"
        for record in arr_queue_records(media_type):
            if record.get(field) != arr_item.get("id"):
                continue
            if media_type == "tv" and seasons is not None:
                season = queue_record_season(record)
                if season is None or season not in seasons:
                    continue
            record_id = record.get("id")
            if record_id is not None and record_id not in queue_ids:
                queue_ids.append(record_id)
            download_id = str(record.get("downloadId") or "").strip().lower()
            if download_id in by_hash:
                matched.add(download_id)
            title = record.get("title") or record.get("sourceTitle") or ""
            for torrent_hash, torrent in by_hash.items():
                if release_titles_match(title, torrent.get("name", "")):
                    matched.add(torrent_hash)
    for grab_hash, grab in (STATE.get("pending_grabs") or {}).items():
        if grab.get("tmdb_id") != tmdb_id or grab.get("media_type") != media_type:
            continue
        if media_type == "tv" and seasons is not None:
            season = grab.get("season")
            if isinstance(season, int):
                if season not in seasons:
                    continue
            else:
                found = torrent_season_numbers(grab.get("release_title", ""))
                if not found or not (found & seasons):
                    continue
        torrent_hash = str(grab_hash).lower()
        if torrent_hash in by_hash:
            matched.add(torrent_hash)
    if arr_item:
        for torrent_hash, torrent in by_hash.items():
            category = str(torrent.get("category") or "")
            if category and category != expected_category:
                continue
            if not torrent_matches_media(torrent.get("name", ""), arr_item, media_type):
                continue
            if media_type == "tv" and seasons is not None:
                found = torrent_season_numbers(torrent.get("name", ""))
                if not (found & seasons):
                    continue
            matched.add(torrent_hash)
    return queue_ids, [by_hash[item] for item in sorted(matched)]


def cancel_imported_reason(media_type, arr_item, request, seasons):
    media = (request or {}).get("media") or {}
    try:
        media_status = int(media.get("status") or 0)
    except (TypeError, ValueError):
        media_status = 0
    if media_status == 5:
        return "Seerr marks this title as already available in Jellyfin."
    if media_type == "movie":
        if arr_item and arr_item.get("hasFile"):
            return "Radarr already has the imported movie file."
        return None
    if arr_item and seasons:
        imported_seasons = []
        for season in arr_item.get("seasons") or []:
            number = season.get("seasonNumber")
            if not isinstance(number, int) or number not in seasons:
                continue
            stats = season.get("statistics") or {}
            if int(stats.get("episodeFileCount") or 0) > 0:
                imported_seasons.append(number)
        if imported_seasons:
            return "Sonarr already has episode files for season(s): " + ", ".join(
                "S%d" % number for number in sorted(imported_seasons)
            ) + "."
    return None


def build_cancel_plan(result, request, all_requests):
    media_type = result.get("mediaType") or request.get("type")
    tmdb_id = result.get("id") or (request.get("media") or {}).get("tmdbId")
    title = result.get("title") if media_type == "movie" else result.get("name")
    if not title:
        title = (request.get("media") or {}).get("title") or (request.get("media") or {}).get("name") or "?"
    date = result.get("releaseDate") if media_type == "movie" else result.get("firstAirDate")
    year = (date or "")[:4]
    seasons = sorted(seerr_request_seasons(request)) if media_type == "tv" else None
    seasons_set = set(seasons or [])
    arr_item = resolve_media({"mediaType": media_type, "id": tmdb_id})
    refusal = cancel_imported_reason(media_type, arr_item, request, seasons_set)
    other_requests = [
        item
        for item in all_requests
        if item.get("id") != request.get("id")
        and item.get("type") == media_type
        and (item.get("media") or {}).get("tmdbId") == tmdb_id
    ]
    remaining_seasons = set()
    for item in other_requests:
        remaining_seasons.update(seerr_request_seasons(item))
    queue_ids = []
    torrents = []
    arr_action = "none"
    unmonitor_seasons = []
    if not refusal:
        queue_ids, torrents = cancel_related_torrents(media_type, tmdb_id, arr_item, seasons_set if media_type == "tv" else None)
        if media_type == "movie":
            arr_action = "delete_movie" if arr_item else "none"
        elif arr_item:
            series_has_files = any(
                int(((season.get("statistics") or {}).get("episodeFileCount") or 0)) > 0
                for season in arr_item.get("seasons") or []
            )
            if not other_requests and not series_has_files:
                arr_action = "delete_series"
            else:
                unmonitor_seasons = sorted(seasons_set - remaining_seasons)
                if unmonitor_seasons:
                    arr_action = "unmonitor"
    media = request.get("media") or {}
    return {
        "media_type": media_type,
        "tmdb_id": tmdb_id,
        "title": title,
        "year": year,
        "seasons": seasons or [],
        "request": request,
        "arr_item": arr_item,
        "refusal": refusal,
        "queue_ids": queue_ids,
        "torrents": torrents,
        "arr_action": arr_action,
        "unmonitor_seasons": unmonitor_seasons,
        "other_requests": other_requests,
        "delete_media": not other_requests,
        "media_id": media.get("id"),
    }


def cancel_plan_text(plan):
    request = plan["request"]
    media = request.get("media") or {}
    lines = [
        "Cancel Seerr request #%s?" % request.get("id"),
        "%s: %s (%s) — TMDB %s" % (
            "Movie" if plan["media_type"] == "movie" else "Series",
            plan["title"],
            plan["year"] or "?",
            plan["tmdb_id"],
        ),
        "Request: %s | media: %s | profile ID: %s" % (
            REQUEST_STATUS.get(request.get("status"), str(request.get("status"))),
            MEDIA_STATUS.get(media.get("status"), str(media.get("status"))),
            request.get("profileId"),
        ),
    ]
    if plan["media_type"] == "tv":
        lines.append(
            "Seasons: " + (", ".join("S%d" % season for season in plan["seasons"]) or "(none recorded)")
        )
    lines.append("")
    lines.append("This will:")
    if plan["torrents"]:
        for torrent in plan["torrents"]:
            size_gb = float(torrent.get("size") or 0) / (1024 ** 3)
            name = torrent.get("name") or torrent.get("hash")
            lines.append(
                " - Remove qBittorrent torrent: %s (%s, %.2f GB)"
                % (str(name)[:120], qbt_progress_text(torrent), size_gb)
            )
    else:
        lines.append(" - qBittorrent torrents: none matched")
    if plan["queue_ids"]:
        lines.append(
            " - Remove %s queue entr%s: %d"
            % (
                "Radarr" if plan["media_type"] == "movie" else "Sonarr",
                "y" if len(plan["queue_ids"]) == 1 else "ies",
                len(plan["queue_ids"]),
            )
        )
    if plan["arr_action"] == "delete_movie":
        lines.append(" - Delete Radarr movie (files included)")
    elif plan["arr_action"] == "delete_series":
        lines.append(" - Delete Sonarr series (files included)")
    elif plan["arr_action"] == "unmonitor":
        lines.append(
            " - Unmonitor Sonarr season(s): " + ", ".join("S%d" % season for season in plan["unmonitor_seasons"])
        )
    lines.append(" - Delete Seerr request #%s" % request.get("id"))
    if plan["delete_media"] and plan["media_id"] is not None:
        lines.append(" - Delete Seerr media record #%s" % plan["media_id"])
    elif plan["other_requests"]:
        lines.append(
            " - Keep Seerr media record (other request(s) remain: %s)"
            % ", ".join("#%s" % item.get("id") for item in plan["other_requests"])
        )
    return "\n".join(lines)


def start_cancel_confirm(chat_id, result, request, all_requests=None):
    if all_requests is None:
        all_requests = seerr_requests()
    plan = build_cancel_plan(result, request, all_requests)
    if plan["refusal"]:
        send_message(
            "Cannot cancel %s: %s\nThe Seerr request remains active."
            % (plan["title"], plan["refusal"])
        )
        return False
    pid = new_pending(
        chat_id,
        "cancel_confirm",
        result={
            key: result.get(key)
            for key in ("id", "mediaType", "title", "name", "releaseDate", "firstAirDate")
        },
        request_id=request.get("id"),
    )
    send_message(
        cancel_plan_text(plan),
        buttons(
            [
                [button("Confirm cancellation", "p:delok:%s" % pid), button("Keep request", "p:cancel:%s" % pid)]
            ]
        ),
    )
    return True


def prune_pending_grabs(media_type, tmdb_id, seasons, deleted_hashes):
    pending_grabs = STATE.get("pending_grabs") or {}
    changed = False
    for grab_hash, grab in list(pending_grabs.items()):
        if str(grab_hash).lower() in deleted_hashes:
            pending_grabs.pop(grab_hash, None)
            changed = True
            continue
        if grab.get("tmdb_id") != tmdb_id or grab.get("media_type") != media_type:
            continue
        if media_type == "movie":
            pending_grabs.pop(grab_hash, None)
            changed = True
            continue
        season = grab.get("season")
        if isinstance(season, int):
            if season in seasons:
                pending_grabs.pop(grab_hash, None)
                changed = True
        else:
            found = torrent_season_numbers(grab.get("release_title", ""))
            if found and found & seasons:
                pending_grabs.pop(grab_hash, None)
                changed = True
    if changed:
        STATE["pending_grabs"] = pending_grabs
        save_state()


def execute_cancel(pid, chat_id):
    pending = PENDING.pop(pid, None)
    if not pending:
        send_message("Cancellation expired; run /cancel <title> again.")
        return
    if READ_ONLY:
        PENDING[pid] = pending
        send_message("Read-only mode: cancellation is disabled.")
        return
    result = pending.get("result") or {}
    request_id = pending.get("request_id")
    try:
        all_requests = seerr_requests()
        target = next((item for item in all_requests if item.get("id") == request_id), None)
        if target is None:
            send_message("Seerr request #%s no longer exists; nothing to cancel." % request_id)
            return
        plan = build_cancel_plan(result, target, all_requests)
        if plan["refusal"]:
            send_message(
                "Cancellation refused: %s\nThe Seerr request remains active."
                % plan["refusal"]
            )
            return
        audit(
            "cancel_execute chat=%s request=%s tmdb=%s type=%s title=%s seasons=%s torrents=%s"
            % (
                chat_id,
                request_id,
                plan.get("tmdb_id"),
                plan.get("media_type"),
                plan.get("title"),
                plan.get("seasons"),
                [str(t.get("hash") or "")[:12] for t in plan.get("torrents") or []],
            )
        )
        lines = ["Cancelled %s (%s):" % (plan["title"], plan["year"] or "?")]
        deleted_hashes = set()
        if plan["torrents"]:
            hashes = [torrent.get("hash") for torrent in plan["torrents"] if torrent.get("hash")]
            try:
                qbt_delete_torrents(hashes, delete_files=True)
            except Exception as exc:
                send_message(
                    "Cancellation aborted before changing Radarr/Sonarr/Seerr: qBittorrent delete failed: "
                    + str(exc)
                )
                return
            deleted_hashes.update(str(item).lower() for item in hashes)
            lines.append("- Removed qBittorrent torrent(s): %s" % ", ".join(
                str(torrent.get("name") or torrent.get("hash"))[:80] for torrent in plan["torrents"]
            ))
        else:
            lines.append("- qBittorrent torrents: none matched")
        arr_name = "Radarr" if plan["media_type"] == "movie" else "Sonarr"
        for queue_id in plan["queue_ids"]:
            if plan["media_type"] == "movie":
                status, data = radarr_api(
                    "DELETE",
                    "/api/v3/queue/%s?removeFromClient=false&blocklist=false&skipRedownload=false&changeCategory=false"
                    % queue_id,
                )
            else:
                status, data = sonarr_api(
                    "DELETE",
                    "/api/v3/queue/%s?removeFromClient=false&blocklist=false&skipRedownload=false&changeCategory=false"
                    % queue_id,
                )
            if status not in (200, 204, 404):
                send_message(
                    "Cancellation incomplete before changing Seerr: %s queue delete failed (HTTP %s) %s"
                    % (arr_name, status, str(data)[:200])
                )
                return
        if plan["queue_ids"]:
            lines.append("- Removed %s queue entr%s" % (
                arr_name,
                "y" if len(plan["queue_ids"]) == 1 else "ies",
            ))
        arr_item = plan["arr_item"]
        if arr_item and plan["arr_action"] == "delete_movie":
            status, data = radarr_api(
                "DELETE",
                "/api/v3/movie/%s?deleteFiles=true&addImportExclusion=false" % arr_item.get("id"),
            )
            if status not in (200, 204, 404):
                send_message(
                    "Cancellation incomplete before deleting Seerr request: Radarr delete failed (HTTP %s) %s"
                    % (status, str(data)[:200])
                )
                return
            lines.append("- Deleted Radarr movie (files included)")
        elif arr_item and plan["arr_action"] == "delete_series":
            status, data = sonarr_api(
                "DELETE",
                "/api/v3/series/%s?deleteFiles=true&addImportExclusion=false" % arr_item.get("id"),
            )
            if status not in (200, 204, 404):
                send_message(
                    "Cancellation incomplete before deleting Seerr request: Sonarr delete failed (HTTP %s) %s"
                    % (status, str(data)[:200])
                )
                return
            lines.append("- Deleted Sonarr series (files included)")
        elif arr_item and plan["arr_action"] == "unmonitor":
            updated = json.loads(json.dumps(arr_item))
            for season in updated.get("seasons") or []:
                if season.get("seasonNumber") in plan["unmonitor_seasons"]:
                    season["monitored"] = False
            status, data = sonarr_api("PUT", "/api/v3/series/%s" % arr_item.get("id"), updated)
            if status not in (200, 202):
                send_message(
                    "Cancellation incomplete before deleting Seerr request: Sonarr update failed (HTTP %s) %s"
                    % (status, str(data)[:200])
                )
                return
            lines.append(
                "- Unmonitored Sonarr season(s): "
                + ", ".join("S%d" % season for season in plan["unmonitor_seasons"])
            )
        status, data = seerr_api("DELETE", "/api/v1/request/%s" % request_id)
        if status not in (200, 204, 404):
            send_message(
                "Cancellation incomplete: Seerr request delete failed (HTTP %s) %s"
                % (status, str(data)[:200])
            )
            return
        lines.append("- Deleted Seerr request #%s" % request_id)
        prune_pending_grabs(
            plan["media_type"],
            plan["tmdb_id"],
            set(plan["seasons"]),
            deleted_hashes,
        )
        if plan["delete_media"] and plan["media_id"] is not None:
            status, data = seerr_api("DELETE", "/api/v1/media/%s" % plan["media_id"])
            if status in (200, 204, 404):
                lines.append("- Deleted Seerr media record #%s" % plan["media_id"])
            else:
                lines.append(
                    "- Warning: Seerr media record #%s not deleted (HTTP %s) %s"
                    % (plan["media_id"], status, str(data)[:120])
                )
        elif plan["other_requests"]:
            lines.append(
                "- Kept Seerr media record (other requests remain: %s)"
                % ", ".join("#%s" % item.get("id") for item in plan["other_requests"])
            )
        send_message("\n".join(lines))
    except Exception as exc:
        send_message("Cancellation failed: " + str(exc)[:300])


def cmd_cancel(chat_id, args):
    query = args.strip()
    if not query:
        pid = LAST_PENDING.get(chat_id)
        pending = PENDING.pop(pid, None) if pid else None
        if pending:
            send_message("Cancelled.")
        else:
            send_message("Nothing pending. Use /cancel <title> to cancel a Seerr request.")
        return
    results = rank_seerr_results(query, seerr_search(query))
    if not results:
        send_message("No Seerr/TMDB result for: " + query)
        return
    result = results[0]
    media_type = result.get("mediaType")
    tmdb_id = result.get("id")
    title = result.get("title") if media_type == "movie" else result.get("name")
    date = result.get("releaseDate") if media_type == "movie" else result.get("firstAirDate")
    year = (date or "")[:4]
    all_requests = seerr_requests()
    requests = request_matches(all_requests, media_type, tmdb_id)
    if not requests:
        send_message(
            "No active Seerr request found for %s (%s)."
            % (title or query, year or "?")
        )
        return
    if len(requests) == 1:
        start_cancel_confirm(chat_id, result, requests[0], all_requests)
        return
    result_summary = {
        key: result.get(key)
        for key in ("id", "mediaType", "title", "name", "releaseDate", "firstAirDate")
    }
    request_ids = [request.get("id") for request in requests[:8]]
    pid = new_pending(
        chat_id,
        "cancel_select",
        result=result_summary,
        request_ids=request_ids,
    )
    lines = [
        "Multiple Seerr requests found for %s (%s):" % (title or query, year or "?"),
        "",
    ]
    rows = []
    for index, request in enumerate(requests[:8]):
        seasons = sorted(seerr_request_seasons(request)) if media_type == "tv" else []
        media = request.get("media") or {}
        label = "#%s — %s — media: %s — profile ID %s" % (
            request.get("id"),
            REQUEST_STATUS.get(request.get("status"), str(request.get("status"))),
            MEDIA_STATUS.get(media.get("status"), str(media.get("status"))),
            request.get("profileId"),
        )
        if seasons:
            label += " — seasons " + ",".join("S%d" % season for season in seasons)
        lines.append("%d. %s" % (index + 1, label))
        rows.append([button("Select #%s" % request.get("id"), "p:csel:%s:%d" % (pid, index))])
    rows.append([button("Cancel", "p:cancel:%s" % pid)])
    send_message("\n".join(lines), buttons(rows))


def show_enqueue_message(chat_id, text, markup):
    send_message(text, markup)


def register_pending_grab(torrent_hash, pending, release, assessment):
    pending_grabs = STATE.setdefault("pending_grabs", {})
    if torrent_hash in pending_grabs:
        return False
    pending_grabs[torrent_hash] = {
        "media_type": pending["media_type"],
        "tmdb_id": pending["tmdb_id"],
        "arr_id": pending["arr_id"],
        "title": pending["title"],
        "release_title": release.get("title"),
        "profile": pending["profile"],
        "season": pending.get("season"),
        "verdict": assessment["verdict"],
        "added_at": time.time(),
        "complete_notified": False,
    }
    save_state()
    return True


def report_existing_torrent(pending, release, assessment, torrent):
    torrent_hash = torrent.get("hash")
    if not torrent_hash:
        send_message("Release is already in qBittorrent, but its hash could not be read: %s" % torrent.get("name"))
        return
    media_type = pending["media_type"]
    arr_name = "Radarr" if media_type == "movie" else "Sonarr"
    if arr_imported(media_type, pending["tmdb_id"]):
        pending_grabs = STATE.setdefault("pending_grabs", {})
        if pending_grabs.pop(torrent_hash, None) is not None:
            save_state()
        send_message(
            "Already available: %s was imported by %s and is available in Seerr/Jellyfin. "
            "No manual grab needed." % (pending["title"], arr_name)
        )
        return
    register_pending_grab(torrent_hash, pending, release, assessment)
    progress = float(torrent.get("progress") or 0) * 100
    if progress >= 99.999:
        send_message(
            "Already complete in qBittorrent: %s. Waiting for %s import; "
            "I will report when it is available."
            % (torrent.get("name"), arr_name)
        )
    else:
        send_message(
            "Already in qBittorrent: %s — %s. Tracking completion; no duplicate added."
            % (torrent.get("name"), qbt_progress_text(torrent))
        )


def grab_candidate(pid, chat_id):
    pending = PENDING.pop(pid, None)
    if not pending:
        send_message("Grab expired; start again with /find.")
        return
    if READ_ONLY:
        PENDING[pid] = pending
        send_message("Read-only mode: manual grab is disabled.")
        return
    release, assessment = pending["candidate"]
    media_type = pending["media_type"]
    if not request_matches(seerr_requests(), media_type, pending["tmdb_id"]):
        send_message(
            "No Seerr request exists for this title anymore; grab cancelled. "
            "Use /request first."
        )
        return
    arr_name = "Radarr" if media_type == "movie" else "Sonarr"
    if media_type == "movie" and arr_imported(media_type, pending["tmdb_id"]):
        send_message(
            "Already available: %s was imported by %s and is available in Seerr/Jellyfin. "
            "No manual grab needed." % (pending["title"], arr_name)
        )
        return
    if media_type == "movie" and arr_queue_count(media_type, pending["arr_id"]) > 0:
        send_message(
            "%s is already handling %s (active queue entry). Use /status; "
            "no manual grab is needed while it downloads." % (arr_name, pending["title"])
        )
        return
    category = "radarr" if media_type == "movie" else "sonarr"
    existing = find_existing_torrent(release)
    if existing:
        report_existing_torrent(pending, release, assessment, existing)
        return
    torrent_hash = None
    raw = ""
    duplicate = False
    refused = False
    try:
        kind, payload, filename = resolve_download(release)
        if kind == "magnet":
            torrent_hash = magnet_info_hash(payload)
            try:
                raw = qbt_add_link(payload, category)
            except urllib.error.HTTPError as exc:
                if exc.code != 409:
                    raise
                duplicate = True
        else:
            torrent_hash = torrent_info_hash(payload)
            try:
                raw = qbt_add_torrent_bytes(payload, filename or "release.torrent", category)
            except urllib.error.HTTPError as exc:
                if exc.code != 409:
                    raise
                duplicate = True
        if not duplicate and str(raw).strip().lower() == "fails.":
            refused = True
    except Exception as exc:
        send_message("Grab failed: " + str(exc))
        return
    if duplicate or refused:
        existing = find_existing_torrent(release, torrent_hash=torrent_hash)
        if existing:
            report_existing_torrent(pending, release, assessment, existing)
            return
        if duplicate:
            send_message(
                "qBittorrent reports this torrent already exists (HTTP 409), but it could not be "
                "matched in the torrent list. Check /status."
            )
        else:
            send_message(
                "Grab failed: qBittorrent refused the torrent (Fails.); it may already exist "
                "or the save path is invalid."
            )
        return
    if not torrent_hash:
        torrent_hash = qbt_hash_from_result(raw, release.get("title", ""))
    if not torrent_hash:
        send_message("Grab was sent to qBittorrent, but the torrent hash could not be confirmed.")
        return
    register_pending_grab(torrent_hash, pending, release, assessment)
    send_message(
        "Grab started: %s\nVerdict: %s\nI will report when the download completes and Radarr/Sonarr imports it."
        % (release.get("title"), assessment["verdict"])
    )


def cmd_grab_from_pending(pid, chat_id, index):
    pending = PENDING.get(pid)
    if not pending or pending.get("kind") != "find_results":
        send_message("Selection expired; run /find again.")
        return
    try:
        release, assessment = pending["candidates"][int(index)]
    except Exception:
        send_message("Invalid candidate.")
        return
    card = candidate_card(release, assessment)
    # Keep the candidate in a new pending confirmation entry.
    confirm_pid = new_pending(
        chat_id,
        "grab_confirm",
        candidate=(release, assessment),
        media_type=pending["media_type"],
        tmdb_id=pending["tmdb_id"],
        arr_id=pending["arr_id"],
        title=pending["title"],
        profile=pending["profile"],
    )
    PENDING.pop(pid, None)
    warning = ""
    if assessment["verdict"] == "BYPASS REQUIRED":
        warning = (
            "\n\nWARNING: this release would be REJECTED by the selected profile. "
            "Confirm only if you explicitly accept the bypass."
        )
    send_message(
        "Confirm manual grab?\n\n"
        + card
        + warning,
        buttons(
            [
                [button("Confirm grab", "p:grabok:%s" % confirm_pid), button("Cancel", "p:cancel:%s" % confirm_pid)]
            ]
        ),
    )


def handle_callback(chat_id, callback_id, data, message):
    answer_callback(callback_id)
    parts = data.split(":")
    if len(parts) < 3 or parts[0] != "p":
        return
    action, pid = parts[1], parts[2]
    pending = PENDING.get(pid)
    message_id = (message or {}).get("message_id") if isinstance(message, dict) else None
    if action == "cancel":
        PENDING.pop(pid, None)
        if message_id:
            edit_message(chat_id, message_id, "Cancelled.", None)
        else:
            send_message("Cancelled.")
        return
    if not pending:
        if message_id:
            edit_message(chat_id, message_id, "This action has expired.", None)
        else:
            send_message("This action has expired.")
        return
    if action == "csel":
        if pending.get("kind") != "cancel_select":
            send_message("This action has expired.")
            return
        try:
            index = int(parts[3])
            request_id = (pending.get("request_ids") or [])[index]
        except Exception:
            send_message("Invalid selection.")
            return
        PENDING.pop(pid, None)
        all_requests = seerr_requests()
        request = next((item for item in all_requests if item.get("id") == request_id), None)
        if request is None:
            if message_id:
                edit_message(chat_id, message_id, "Seerr request #%s no longer exists." % request_id, None)
            else:
                send_message("Seerr request #%s no longer exists." % request_id)
            return
        if message_id:
            edit_message(chat_id, message_id, "Request #%s selected; confirmation sent below." % request_id, None)
        start_cancel_confirm(chat_id, pending.get("result") or {}, request, all_requests)
        return
    if action == "delok":
        if pending.get("kind") != "cancel_confirm":
            send_message("This action has expired.")
            return
        execute_cancel(pid, chat_id)
        if message_id:
            edit_message(chat_id, message_id, "Cancellation processed.", None)
        return
    if action == "reqpick":
        index = int(parts[3])
        pending["selected"] = index
        selected = pending["results"][index]
        title = selected.get("title") if selected.get("mediaType") == "movie" else selected.get("name")
        if pending.get("profile"):
            label = "Selected: %s (%s) — %s" % (
                title,
                selected.get("id"),
                PROFILES[pending["profile"]]["name"],
            )
            if message_id:
                edit_message(chat_id, message_id, label, None)
            else:
                send_message(label)
            continue_request_after_profile(pid, chat_id)
            return
        if is_french_original(selected):
            pending["profile"] = "vf"
            pending["auto_profile"] = True
            label = "Selected: %s (%s) — %s (default for French original)" % (
                title,
                selected.get("id"),
                PROFILES["vf"]["name"],
            )
            if message_id:
                edit_message(chat_id, message_id, label, None)
            else:
                send_message(label)
            continue_request_after_profile(pid, chat_id)
            return
        pending["kind"] = "profile_select"
        if message_id:
            edit_message(
                chat_id,
                message_id,
                "Selected: %s (%s)\nChoose a quality profile:" % (title, selected.get("id")),
                profile_keyboard(pid),
            )
        else:
            send_message("Selected: %s\nChoose a quality profile:" % title, profile_keyboard(pid))
        return
    if action == "prof":
        pending["profile"] = parts[3]
        continue_request_after_profile(pid, chat_id)
        return
    if action == "sstog":
        season = int(parts[3])
        selected = set(pending.get("selected_seasons") or [])
        if season in selected:
            selected.remove(season)
        else:
            selected.add(season)
        pending["selected_seasons"] = sorted(selected)
        show_season_selection(pid, chat_id, edit_message_id=message_id)
        return
    if action == "ssall":
        pending["selected_seasons"] = sorted(
            s for s in pending["seasons"] if s not in (pending.get("existing_seasons") or [])
        )
        show_season_selection(pid, chat_id, edit_message_id=message_id)
        return
    if action == "reqok":
        create_seerr_request(pid, chat_id)
        if message_id:
            edit_message(chat_id, message_id, "Request submitted to Seerr.", None)
        return
    if action == "fsel":
        cmd_grab_from_pending(pid, chat_id, int(parts[3]))
        if message_id:
            edit_message(chat_id, message_id, "Selected release; confirmation sent below.", None)
        return
    if action == "grabok":
        grab_candidate(pid, chat_id)
        if message_id:
            edit_message(chat_id, message_id, "Grab confirmation processed.", None)
        return


# ---------------------------------------------------------------------------
# Background pending grab monitor
# ---------------------------------------------------------------------------


def monitor_grabs():
    pending = STATE.get("pending_grabs") or {}
    if not pending:
        return
    torrents = {t.get("hash"): t for t in qbt_torrents()}
    changed = False
    for torrent_hash, grab in list(pending.items()):
        torrent = torrents.get(torrent_hash)
        if torrent is None:
            send_message("Grab no longer in qBittorrent: %s" % grab.get("release_title"))
            pending.pop(torrent_hash, None)
            changed = True
            continue
        if float(torrent.get("progress") or 0) >= 1.0 and not grab.get("complete_notified"):
            if arr_imported(grab.get("media_type"), grab.get("tmdb_id")):
                send_message("Grabbed release imported by Radarr/Sonarr: %s" % grab.get("title"))
                pending.pop(torrent_hash, None)
                changed = True
            else:
                grab["complete_notified"] = True
                changed = True
                send_message(
                    "Download complete in qBittorrent: %s\nWaiting for Radarr/Sonarr import. Use /status for details."
                    % grab.get("release_title")
                )
    if changed:
        STATE["pending_grabs"] = pending
        save_state()


# ---------------------------------------------------------------------------
# Bot loop / CLI
# ---------------------------------------------------------------------------


def dispatch_text(chat_id, text):
    if not text:
        return
    if text.startswith("/"):
        command, _, args = text.partition(" ")
        command = command.split("@")[0].lower()
        if command in ("/start", "/help"):
            cmd_help(chat_id, args)
        elif command == "/request":
            cmd_request(chat_id, args)
        elif command == "/status":
            cmd_status(chat_id, args)
        elif command == "/find":
            cmd_find(chat_id, args)
        elif command == "/diagnose":
            cmd_diagnose(chat_id, args)
        elif command == "/confirm":
            cmd_confirm(chat_id, args)
        elif command == "/cancel":
            cmd_cancel(chat_id, args)
        else:
            send_message("Unknown command. Use /help.")
    else:
        send_message("Use /help to see available commands.")


def handle_update(update):
    if "message" in update:
        message = update["message"]
        chat = message.get("chat") or {}
        if int(chat.get("id", 0)) != TG_CHAT_ID:
            return
        dispatch_text(TG_CHAT_ID, message.get("text", ""))
    elif "callback_query" in update:
        query = update["callback_query"]
        message = query.get("message") or {}
        chat = message.get("chat") or {}
        if int(chat.get("id", 0)) != TG_CHAT_ID:
            answer_callback(query.get("id", ""))
            return
        handle_callback(TG_CHAT_ID, query.get("id", ""), query.get("data", ""), message)


def poll_loop():
    load_state()
    offset = None
    last_monitor = 0.0
    backoff = 1.0
    while True:
        try:
            if time.time() - last_monitor > 20:
                monitor_grabs()
                last_monitor = time.time()
            payload = {"timeout": 25, "allowed_updates": ["message", "callback_query"]}
            if offset is not None:
                payload["offset"] = offset
            updates = tg_call("getUpdates", payload, timeout=35)
            if updates is None:
                log("telegram poll failed; retrying in %.0fs" % backoff)
                time.sleep(backoff)
                backoff = min(backoff * 2, 60.0)
                continue
            backoff = 1.0
            for update in updates:
                offset = update.get("update_id", 0) + 1
                try:
                    handle_update(update)
                except Exception as exc:
                    log("update handling failed: " + str(exc))
                    send_message("Error while handling command: " + str(exc)[:300])
        except KeyboardInterrupt:
            return
        except Exception as exc:
            log("poll failed: " + str(exc))
            time.sleep(backoff)
            backoff = min(backoff * 2, 60.0)


def main():
    global DRY_RUN
    args = sys.argv[1:]
    if args and args[0] == "--once":
        DRY_RUN = True
        load_state()
        dispatch_text(TG_CHAT_ID or 1, " ".join(args[1:]))
        return
    if args and args[0] == "--help":
        print(help_text())
        return
    poll_loop()


if __name__ == "__main__":
    main()
