{
  config,
  lib,
  pkgs,
  ...
}:
let
  webAddress = "10.201.0.2";
  webPort = toString config.nixflix.jellyfin.network.internalHttpPort;
  dataRoot = "/srv/homelab-media";
  secretsFile = ../../secrets/jellyfin.json;
  inherit (config.sops) secrets;
in
{
  imports = [
    ./jellyfin-abyss.nix
    ./jellyfin-subtitles.nix
  ];

  config = lib.mkMerge [
    {
      sops.secrets = {
        media-jellyfin-api = {
          sopsFile = secretsFile;
          key = "api-key";
          restartUnits = [ "jellyfin.service" ];
        };
        media-jellyfin-admin = {
          sopsFile = secretsFile;
          key = "admin-password";
          restartUnits = [ "jellyfin-users.service" ];
        };
      };
    }
    (lib.mkIf (secrets ? media-jellyfin-api && secrets ? media-jellyfin-admin) {
      nixflix = {
        enable = true;
        stateDir = "/var/lib/homelab-media";
        mediaDir = "${dataRoot}/library";
        downloadsDir = "${dataRoot}/downloads";
        nginx.enable = false;
        caddy.enable = false;

        jellyfin = {
          enable = true;
          openFirewall = false;
          network.localNetworkAddresses = [
            "127.0.0.1"
            webAddress
          ];
          apiKey._secret = secrets.media-jellyfin-api.path;
          users.admin = {
            password._secret = secrets.media-jellyfin-admin.path;
            policy.isAdministrator = true;
          };
          libraries = {
            Movies = {
              collectionType = "movies";
              paths = [ "${dataRoot}/library/movies" ];
            };
            Shows = {
              collectionType = "tvshows";
              paths = [ "${dataRoot}/library/tv" ];
            };
          };
        };
      };

      networking.interfaces.lo.ipv4.addresses = [
        {
          address = webAddress;
          prefixLength = 32;
        }
      ];

      # The connector is local. Accept Jellyfin connections and their replies
      # on loopback before dropping other traffic to the pilot address.
      networking.firewall.extraCommands = ''
        iptables -I nixos-fw 1 -d ${webAddress} -j DROP
        iptables -I nixos-fw 1 -i lo -d ${webAddress} -p tcp --sport ${webPort} -m conntrack --ctstate ESTABLISHED -j ACCEPT
        iptables -I nixos-fw 1 -i lo -d ${webAddress} -p tcp --dport ${webPort} -j ACCEPT
      '';

      systemd.services.jellyfin = {
        after = [
          "network-addresses-lo.service"
          "firewall.service"
        ];
        requires = [
          "network-addresses-lo.service"
          "firewall.service"
        ];
      };

      systemd.tmpfiles.settings."10-homelab-media" =
        lib.genAttrs [ "${dataRoot}/library/movies" "${dataRoot}/library/tv" ]
          (_: {
            d = {
              mode = "2775";
              inherit (config.nixflix.globals.libraryOwner) user group;
            };
          });

      # Keep upstream ordering and key injection. Only replace the root helper's
      # read/check script so systemd can give it a single decrypted credential.
      systemd.services.jellyfin-api-key = {
        serviceConfig = {
          LoadCredential = "apiKey:${secrets.media-jellyfin-api.path}";
          CapabilityBoundingSet = [ "CAP_DAC_READ_SEARCH" ];
          NoNewPrivileges = true;
          PrivateDevices = true;
          ProtectHome = true;
          ProtectSystem = "strict";
          RestrictAddressFamilies = [ "AF_UNIX" ];
          InaccessiblePaths = [
            "-/var/lib/sops-nix"
            "-/run/secrets"
            "-/run/secrets.d"
            "-/run/credentials/cloudflared-homelab-pi.service"
          ];
        };

        script = lib.mkForce ''
          set -eu
          expected=$(cat "$CREDENTIALS_DIRECTORY/apiKey")
          stored=$(${pkgs.sqlite}/bin/sqlite3 -readonly \
            '${config.nixflix.jellyfin.dataDir}/data/jellyfin.db' \
            "SELECT AccessToken FROM ApiKeys WHERE Name='nixflix'" 2>/dev/null || true)
          if [ "$stored" = "$expected" ]; then
            echo "API key is already correct, no changes needed"
            exit 0
          fi

          echo "Restarting Jellyfin to inject its API key..."
          systemctl restart jellyfin.service
        '';
      };
    })
  ];
}
