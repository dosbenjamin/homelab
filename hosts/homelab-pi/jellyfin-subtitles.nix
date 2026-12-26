{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixflix.jellyfin;

  basePath = lib.optionalString (
    cfg.network.baseUrl != ""
  ) "/${lib.removeSuffix "/" (lib.removePrefix "/" cfg.network.baseUrl)}";

  apiBaseUrl =
    if cfg.network.baseUrl == "" then
      "http://${cfg.connectionAddress}:${toString cfg.network.internalHttpPort}"
    else
      "http://${cfg.connectionAddress}:${toString cfg.network.internalHttpPort}/${cfg.network.baseUrl}";

  desiredPreferences = pkgs.writeText "jellyfin-subtitle-preferences.json" (
    builtins.toJSON {
      SubtitleLanguagePreference = "fra";
      SubtitleMode = "Smart";
    }
  );
in
{
  config = lib.mkIf cfg.enable {
    systemd.services.jellyfin-subtitle-preferences = {
      description = "Configure Jellyfin French subtitle preferences";
      after = [
        "jellyfin-api-ready.target"
        "jellyfin-users.service"
      ];
      requires = [
        "jellyfin-api-ready.target"
        "jellyfin-users.service"
      ];
      before = [ "jellyfin-ready.target" ];
      requiredBy = [ "jellyfin-ready.target" ];

      path = [
        pkgs.coreutils
        pkgs.curl
        pkgs.jq
      ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        LoadCredential = "apiKey:${config.sops.secrets.media-jellyfin-api.path}";
        NoNewPrivileges = true;
        PrivateTmp = true;
      };

      script = ''
        set -eu

        BASE_URL=${lib.escapeShellArg apiBaseUrl}
        umask 077
        API_KEY=$(cat "$CREDENTIALS_DIRECTORY/apiKey")
        AUTH_HEADER=$(mktemp)
        RESPONSE=$(mktemp)
        PAYLOAD=$(mktemp)
        trap 'rm -f "$AUTH_HEADER" "$RESPONSE" "$PAYLOAD"' EXIT

        printf 'MediaBrowser Client="Jellyfin Subtitle Setup", Device="NixOS", DeviceId="jellyfin-subtitle-setup", Version="1.0", Token="%s"' "$API_KEY" > "$AUTH_HEADER"

        curl -fsS \
          --variable auth@"$AUTH_HEADER" \
          --expand-header 'Authorization: {{auth:trim}}' \
          "$BASE_URL/Users" \
          -o "$RESPONSE"

        USER_ID=$(jq -r --arg name admin '
          [ .[] | select((.Name | ascii_downcase) == ($name | ascii_downcase)) ]
          | if length == 1 then .[0].Id
            else error("expected exactly one admin user")
            end
        ' "$RESPONSE")

        CURRENT=$(jq -c --arg name admin '
          .[] | select((.Name | ascii_downcase) == ($name | ascii_downcase)) | .Configuration
        ' "$RESPONSE")

        if jq -e --slurpfile desired ${desiredPreferences} '
          .SubtitleLanguagePreference == $desired[0].SubtitleLanguagePreference
          and .SubtitleMode == $desired[0].SubtitleMode
        ' <<< "$CURRENT" >/dev/null; then
          echo "Jellyfin subtitle preferences already configured"
          exit 0
        fi

        jq -c --slurpfile desired ${desiredPreferences} '. + $desired[0]' <<< "$CURRENT" > "$PAYLOAD"

        curl -fsS \
          --variable auth@"$AUTH_HEADER" \
          --expand-header 'Authorization: {{auth:trim}}' \
          -X POST \
          -H 'Content-Type: application/json' \
          --data-binary @"$PAYLOAD" \
          "$BASE_URL/Users/Configuration?userId=$USER_ID"
        echo "Jellyfin subtitle preferences configured"
      '';
    };
  };
}
