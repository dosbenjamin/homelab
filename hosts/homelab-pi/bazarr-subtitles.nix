{
  config,
  lib,
  pkgs,
  ...
}:
let
  apiBaseUrl = "http://127.0.0.1:${toString config.services.bazarr.settings.general.port}/api";

  # Single French profile: full French subtitles for non-French audio (VOSTFR)
  # and forced French subtitles only when the audio is already French (VF).
  desiredProfiles = [
    {
      profileId = 1;
      name = "Français (VOSTFR/VF)";
      cutoff = 2;
      items = [
        {
          id = 1;
          language = "fr";
          forced = "False";
          hi = "False";
          audio_exclude = "True";
          audio_only_include = "False";
        }
        {
          id = 2;
          language = "fr";
          forced = "True";
          hi = "False";
          audio_exclude = "False";
          audio_only_include = "True";
        }
      ];
      mustContain = [ ];
      mustNotContain = [ ];
      originalFormat = null;
      tag = null;
    }
  ];
  desiredProfilesFile = pkgs.writeText "bazarr-language-profiles.json" (
    builtins.toJSON desiredProfiles
  );
in
{
  sops.secrets.media-bazarr-api = {
    sopsFile = ../../secrets/bazarr-api.json;
    key = "api-key";
    restartUnits = [
      "bazarr.service"
      "bazarr-subtitles.service"
    ];
  };

  services.bazarr.settings = {
    auth.apikey._secret = config.sops.secrets.media-bazarr-api.path;
    general = {
      # Free providers that need no account: French/English archives, episode
      # databases, embedded subtitle extraction and generic catalogues.
      enabled_providers = [
        "soustitreseu"
        "subf2m"
        "subvault"
        "embeddedsubtitles"
        "tvsubtitles"
        "bsplayer"
        "yifysubtitles"
      ];
      use_embedded_subs = true;
      movie_default_enabled = true;
      serie_default_enabled = true;
      movie_default_profile = "1";
      serie_default_profile = "1";
    };
    subf2m = {
      # subf2m rejects requests without a configured browser user agent.
      user_agent = "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";
    };
  };

  systemd.services.bazarr-subtitles = {
    description = "Reconcile Bazarr language profile and enabled subtitle languages";
    after = [ "bazarr.service" ];
    requires = [ "bazarr.service" ];
    wantedBy = [ "multi-user.target" ];

    path = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      TimeoutStartSec = "300s";
      LoadCredential = "bazarr-api-key:${config.sops.secrets.media-bazarr-api.path}";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectSystem = "strict";
      ProtectHome = true;
    };

    script = ''
      set -eu

      BASE_URL=${lib.escapeShellArg apiBaseUrl}
      umask 077
      API_KEY=$(cat "$CREDENTIALS_DIRECTORY/bazarr-api-key")
      AUTH_HEADER=$(mktemp)
      PROFILES=$(mktemp)
      LANGUAGES=$(mktemp)
      trap 'rm -f "$AUTH_HEADER" "$PROFILES" "$LANGUAGES"' EXIT
      printf 'X-API-KEY: %s\n' "$API_KEY" > "$AUTH_HEADER"

      curl_api() {
        curl -fsS \
          --variable key@"$AUTH_HEADER" \
          --expand-header '{{key:trim}}' \
          "$@"
      }

      ready=0
      for _ in $(seq 1 120); do
        if curl_api "$BASE_URL/system/status" >/dev/null 2>&1; then
          ready=1
          break
        fi
        sleep 2
      done
      if [ "$ready" -ne 1 ]; then
        echo "Bazarr API did not become ready" >&2
        exit 1
      fi

      curl_api "$BASE_URL/system/languages/profiles" -o "$PROFILES"
      curl_api "$BASE_URL/system/languages" -o "$LANGUAGES"

      french_enabled=$(jq -r '[.[] | select(.code2 == "fr" and .enabled == true)] | length' "$LANGUAGES")
      profiles_match=$(jq -r --slurpfile want ${desiredProfilesFile} '
        . as $have
        | ($want[0]) as $w
        | (($have | length) == ($w | length))
          and all($w[];
            . as $expected
            | ($have | map(select(
                .profileId == $expected.profileId
                and .name == $expected.name
                and .cutoff == $expected.cutoff
                and ((.items // []) == ($expected.items // []))
                and ((.mustContain // []) == ($expected.mustContain // []))
                and ((.mustNotContain // []) == ($expected.mustNotContain // []))
                and ((.originalFormat // null) == ($expected.originalFormat // null))
                and ((.tag // null) == ($expected.tag // null))
              )) | length) == 1
          )
      ' "$PROFILES")

      if [ "$french_enabled" = "1" ] && [ "$profiles_match" = "true" ]; then
        echo "Bazarr language profile already configured"
      else
        curl_api -X POST \
          --data-urlencode "languages-enabled=fr" \
          --data-urlencode "languages-profiles@${desiredProfilesFile}" \
          "$BASE_URL/system/settings" >/dev/null
        echo "Bazarr language profile configured"
      fi

      # Backfill items imported before the profile existed; new items receive
      # the default profile from Bazarr's normal Radarr/Sonarr sync.
      MOVIES=$(mktemp)
      SERIES=$(mktemp)
      trap 'rm -f "$AUTH_HEADER" "$PROFILES" "$LANGUAGES" "$MOVIES" "$SERIES"' EXIT
      curl_api "$BASE_URL/movies?start=0&length=100000" -o "$MOVIES"
      curl_api "$BASE_URL/series?start=0&length=100000" -o "$SERIES"

      jq -r '(.data // [])[] | select(.profileId == null) | .radarrId' "$MOVIES" |
        while IFS= read -r id; do
          [ -n "$id" ] || continue
          curl_api -X POST "$BASE_URL/movies?radarrid=$id&profileid=1" >/dev/null
          echo "Assigned profile to movie $id"
        done

      jq -r '(.data // [])[] | select(.profileId == null) | .sonarrSeriesId' "$SERIES" |
        while IFS= read -r id; do
          [ -n "$id" ] || continue
          curl_api -X POST "$BASE_URL/series?seriesid=$id&profileid=1" >/dev/null
          echo "Assigned profile to series $id"
        done
    '';
  };
}
