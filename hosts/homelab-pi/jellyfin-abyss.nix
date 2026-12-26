{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixflix.jellyfin;

  # Pinned to main at bd6362a (2026-12-20), after v1.2.3, because the
  # unreleased commits contain the Jellyfin 12 compatibility fixes. The
  # repository uses the MIT license.
  abyss = pkgs.fetchFromGitHub {
    owner = "AumGupta";
    repo = "abyss-jellyfin";
    rev = "bd6362a08a4a67c07cee1c2de91764549fc12d28";
    hash = "sha256-p01PrqH2Ex9JwCY6L2cMI1i1GMwrcSCqkjo00MJgH00=";
  };

  jellyfinWebAbyss = pkgs.runCommand "jellyfin-web-abyss" { } ''
    mkdir -p "$out/share"
    cp -a ${pkgs.jellyfin-web}/share/jellyfin-web "$out/share/jellyfin-web"
    chmod -R u+w "$out/share/jellyfin-web"

    install -Dm0644 ${abyss}/abyss.css "$out/share/jellyfin-web/abyss/abyss.css"
    install -Dm0644 ${abyss}/scripts/spotlight/spotlight.html "$out/share/jellyfin-web/ui/spotlight.html"
    install -Dm0644 ${abyss}/scripts/spotlight/spotlight.css "$out/share/jellyfin-web/ui/spotlight.css"
    install -Dm0644 ${abyss}/scripts/spotlight/spotlight-loader.js "$out/share/jellyfin-web/ui/spotlight-loader.js"

    substituteInPlace "$out/share/jellyfin-web/index.html" \
      --replace-fail '</body>' '<script src="ui/spotlight-loader.js" data-abyss-spotlight></script></body>'
    grep -qF 'data-abyss-spotlight' "$out/share/jellyfin-web/index.html"
  '';

  # Reuse the cached jellyfin build and point only its wrapper's hard-coded
  # webdir at the patched web client. Overriding pkgs.jellyfin's jellyfin-web
  # argument would rebuild the whole .NET application for a theme change.
  jellyfinAbyss =
    pkgs.runCommand "jellyfin-abyss"
      {
        pname = "jellyfin";
        version = pkgs.jellyfin.version;
        meta = (pkgs.jellyfin.meta or { }) // {
          mainProgram = "jellyfin";
        };
      }
      ''
        mkdir -p "$out/bin"
        for entry in ${pkgs.jellyfin}/*; do
          name=$(basename "$entry")
          if [ "$name" != "bin" ]; then
            ln -s "$entry" "$out/$name"
          fi
        done

        cp -a ${pkgs.jellyfin}/bin/. "$out/bin/"
        chmod -R u+w "$out/bin"
        substituteInPlace "$out/bin/jellyfin" \
          --replace-fail '${pkgs.jellyfin-web}/share/jellyfin-web' '${jellyfinWebAbyss}/share/jellyfin-web'
      '';

  basePath = lib.optionalString (
    cfg.network.baseUrl != ""
  ) "/${lib.removeSuffix "/" (lib.removePrefix "/" cfg.network.baseUrl)}";

  apiBaseUrl =
    if cfg.network.baseUrl == "" then
      "http://${cfg.connectionAddress}:${toString cfg.network.internalHttpPort}"
    else
      "http://${cfg.connectionAddress}:${toString cfg.network.internalHttpPort}/${cfg.network.baseUrl}";

  displayPreferences = pkgs.writeText "jellyfin-abyss-display-preferences.json" (
    builtins.toJSON {
      ShowBackdrop = true;
      CustomPrefs = {
        appTheme = "dark";
        dashboardTheme = "dark";
        homesection0 = "resume";
        homesection1 = "nextup";
        homesection2 = "smalllibrarytiles";
        homesection3 = "latestmedia";
        homesection4 = "none";
        homesection5 = "none";
        homesection6 = "none";
        homesection7 = "none";
        homesection8 = "none";
        homesection9 = "none";
      };
    }
  );
in
{
  config = lib.mkIf cfg.enable {
    nixflix.jellyfin = {
      package = jellyfinAbyss;
      branding.customCss = ''
        @import url('${basePath}/web/abyss/abyss.css');
      '';
    };

    systemd.services.jellyfin-abyss-preferences = {
      description = "Configure Jellyfin display preferences for the Abyss theme";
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
        API_KEY=$(cat "$CREDENTIALS_DIRECTORY/apiKey")
        AUTH_HEADER=$(mktemp)
        RESPONSE=$(mktemp)
        PAYLOAD=$(mktemp)
        trap 'rm -f "$AUTH_HEADER" "$RESPONSE" "$PAYLOAD"' EXIT

        printf 'MediaBrowser Client="Abyss Setup", Device="NixOS", DeviceId="abyss-setup", Version="1.0", Token="%s"' "$API_KEY" > "$AUTH_HEADER"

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

        curl -fsS \
          --variable auth@"$AUTH_HEADER" \
          --expand-header 'Authorization: {{auth:trim}}' \
          "$BASE_URL/DisplayPreferences/usersettings?userId=$USER_ID&client=emby" \
          -o "$RESPONSE"

        jq --slurpfile desired ${displayPreferences} '
          ($desired[0]) as $d
          | .ShowBackdrop = $d.ShowBackdrop
          | .CustomPrefs = ((.CustomPrefs // {}) + $d.CustomPrefs)
        ' "$RESPONSE" > "$PAYLOAD"

        if [ "$(jq -S . "$RESPONSE")" = "$(jq -S . "$PAYLOAD")" ]; then
          echo "Jellyfin Abyss display preferences already configured"
          exit 0
        fi

        curl -fsS \
          --variable auth@"$AUTH_HEADER" \
          --expand-header 'Authorization: {{auth:trim}}' \
          -X POST \
          -H 'Content-Type: application/json' \
          --data-binary @"$PAYLOAD" \
          "$BASE_URL/DisplayPreferences/usersettings?userId=$USER_ID&client=emby"
        echo "Jellyfin Abyss display preferences configured"
      '';
    };
  };
}
