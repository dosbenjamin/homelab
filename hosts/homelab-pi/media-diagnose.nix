{ pkgs, ... }:
let
  diagnose = pkgs.writeScriptBin "homelab-media-diagnose" ''
    #!${pkgs.python3}/bin/python3
    import collections
    import json
    import os
    import re
    import sys
    import urllib.error
    import urllib.request

    RADARR = ("http://127.0.0.1:7878", "/run/secrets/media-radarr-api")
    SONARR = ("http://127.0.0.1:8989", "/run/secrets/media-sonarr-api")
    FRENCH_MARKERS = re.compile(
        r"(french|vff|vf2|vfq|truefrench|multi|quebec|fran[cç]ais|\bvf\b|vostfr)",
        re.I,
    )

    def usage():
        print("usage: sudo homelab-media-diagnose movie <id|title>")
        print("       sudo homelab-media-diagnose series <id|title>")
        sys.exit(2)

    def get(base, path, key):
        request = urllib.request.Request(base + path, headers={"X-Api-Key": key})
        try:
            with urllib.request.urlopen(request, timeout=240) as response:
                return response.status, json.load(response)
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read().decode("utf-8", "replace")[:500]
        except Exception as exc:
            return None, str(exc)

    def read_key(path):
        try:
            return open(path, encoding="utf-8").read().strip()
        except PermissionError:
            print("Cannot read " + path + "; run this command with sudo.", file=sys.stderr)
            sys.exit(2)

    def choose_item(kind, selector, items):
        if selector.isdigit():
            matches = [item for item in items if str(item.get("id")) == selector]
        else:
            needle = selector.casefold()
            matches = [item for item in items if needle in str(item.get("title", "")).casefold()]
        if len(matches) != 1:
            print("Expected exactly one " + kind + " match for " + selector + ", found " + str(len(matches)))
            for item in matches[:20]:
                print(" ", item.get("id"), item.get("title"))
            sys.exit(1)
        return matches[0]

    def main():
        if len(sys.argv) != 3:
            usage()
        kind = sys.argv[1].lower()
        selector = sys.argv[2]
        if kind == "movie":
            base, key_path = RADARR
            item_path = "/api/v3/movie"
            release_param = "movieId"
        elif kind == "series":
            base, key_path = SONARR
            item_path = "/api/v3/series"
            release_param = "seriesId"
        else:
            usage()
        key = read_key(key_path)
        code, items = get(base, item_path, key)
        if code != 200 or not isinstance(items, list):
            print("Could not read " + kind + " list: HTTP " + str(code) + " " + str(items))
            sys.exit(1)
        item = choose_item(kind, selector, items)
        item_id = item.get("id")
        profiles = get(base, "/api/v3/qualityprofile", key)[1]
        profile = next((p for p in profiles if p.get("id") == item.get("qualityProfileId")), {})
        print("=== " + str(item.get("title")) + " (id " + str(item_id) + ") ===")
        print("profile:", profile.get("name"), "| hasFile:", item.get("hasFile"), "| monitored:", item.get("monitored"))
        print("searching releases (this can take a minute)...")
        code, releases = get(base, "/api/v3/release?" + release_param + "=" + str(item_id), key)
        if code != 200 or not isinstance(releases, list):
            print("Release search failed: HTTP " + str(code) + " " + str(releases))
            sys.exit(1)
        print("releases:", len(releases), "| approved:", sum(1 for r in releases if not r.get("rejected")))
        reasons = collections.Counter()
        for release in releases:
            for reason in release.get("rejections") or []:
                reasons[str(reason)[:160]] += 1
        print("top rejection reasons:")
        for reason, count in reasons.most_common(8):
            print(" ", count, reason)
        print("French/multi candidates:")
        found = False
        for release in releases:
            if not FRENCH_MARKERS.search(str(release.get("title", ""))):
                continue
            found = True
            quality = (release.get("quality") or {}).get("quality", {}).get("name")
            size_gb = round(float(release.get("size") or 0) / (1024 ** 3), 2)
            print(" -", release.get("title"))
            print(
                "   indexer=" + str(release.get("indexer"))
                + " quality=" + str(quality)
                + " size_gb=" + str(size_gb)
                + " seeders=" + str(release.get("seeders"))
                + " score=" + str(release.get("customFormatScore"))
                + " rejected=" + str(bool(release.get("rejected")))
            )
            if release.get("rejections"):
                for reason in release.get("rejections")[:5]:
                    print("   rejected:", reason)
        if not found:
            print("  none")
        approved = [r for r in releases if not r.get("rejected")]
        if approved:
            print("approved releases:")
            for release in sorted(approved, key=lambda r: (r.get("seeders") or 0), reverse=True)[:10]:
                quality = (release.get("quality") or {}).get("quality", {}).get("name")
                print(" -", release.get("title"), "|", quality, "| seeders", release.get("seeders"))

    if __name__ == "__main__":
        main()
  '';
in
{
  environment.systemPackages = [ diagnose ];
}
