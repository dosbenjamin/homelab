{
  config,
  lib,
  ...
}:
let
  inherit (config.nixflix) mediaDir stateDir;
  inherit (config.nixflix.globals.libraryOwner) user group;
  secretsFile = ../../secrets/media-stack.json;
  secretPath = name: config.sops.secrets.${name}.path;
  # Dedicated loopback address for Seerr over the private Cloudflare route.
  seerrWebAddress = "10.201.0.3";
  seerrPort = toString config.nixflix.seerr.port;
in
{
  imports = [
    ./bazarr-subtitles.nix
    ./public-indexers.nix
  ];

  sops.secrets = {
    media-radarr-api = {
      sopsFile = secretsFile;
      key = "radarr-api-key";
      restartUnits = [
        "radarr.service"
        "radarr-setup.service"
        "bazarr.service"
      ];
    };
    media-radarr-password = {
      sopsFile = secretsFile;
      key = "radarr-password";
      restartUnits = [
        "radarr.service"
        "radarr-setup.service"
      ];
    };
    media-sonarr-api = {
      sopsFile = secretsFile;
      key = "sonarr-api-key";
      restartUnits = [
        "sonarr.service"
        "sonarr-setup.service"
        "bazarr.service"
      ];
    };
    media-sonarr-password = {
      sopsFile = secretsFile;
      key = "sonarr-password";
      restartUnits = [
        "sonarr.service"
        "sonarr-setup.service"
      ];
    };
    media-prowlarr-api = {
      sopsFile = secretsFile;
      key = "prowlarr-api-key";
      restartUnits = [
        "prowlarr.service"
        "prowlarr-setup.service"
      ];
    };
    media-prowlarr-password = {
      sopsFile = secretsFile;
      key = "prowlarr-password";
      restartUnits = [
        "prowlarr.service"
        "prowlarr-setup.service"
      ];
    };
    media-seerr-api = {
      sopsFile = secretsFile;
      key = "seerr-api-key";
      restartUnits = [
        "seerr-env.service"
        "seerr.service"
        "seerr-setup.service"
      ];
    };
    media-qbittorrent-password = {
      sopsFile = secretsFile;
      key = "qbittorrent-password";
      restartUnits = [
        "radarr-downloadclients.service"
        "sonarr-downloadclients.service"
        "prowlarr-downloadclients.service"
      ];
    };
  };

  nixflix = {
    radarr = {
      enable = true;
      config = {
        apiKey._secret = secretPath "media-radarr-api";
        hostConfig = {
          username = "admin";
          password._secret = secretPath "media-radarr-password";
        };
      };
    };
    sonarr = {
      enable = true;
      config = {
        apiKey._secret = secretPath "media-sonarr-api";
        hostConfig = {
          username = "admin";
          password._secret = secretPath "media-sonarr-password";
        };
      };
    };
    prowlarr = {
      enable = true;
      config = {
        apiKey._secret = secretPath "media-prowlarr-api";
        hostConfig = {
          username = "admin";
          password._secret = secretPath "media-prowlarr-password";
        };
      };
    };
    seerr = {
      enable = true;
      # Reachable only on the dedicated loopback address through the private
      # Cloudflare route; no LAN or wildcard listener is declared.
      bindAddress = seerrWebAddress;
      apiKey._secret = secretPath "media-seerr-api";
      radarr.Radarr = {
        apiKey._secret = secretPath "media-radarr-api";
        activeDirectory = builtins.head config.nixflix.radarr.mediaDirs;
        activeProfileName = "VOSTFR 1080p";
        isDefault = true;
      };
      sonarr.Sonarr = {
        apiKey._secret = secretPath "media-sonarr-api";
        activeDirectory = builtins.head config.nixflix.sonarr.mediaDirs;
        activeAnimeDirectory = builtins.head config.nixflix.sonarr.mediaDirs;
        activeProfileName = "VOSTFR 1080p";
        isDefault = true;
      };
    };
    # The pilot and the Nixflix Arr defaults both declare these library paths;
    # replace the merged list so Jellyfin receives one path per library.
    jellyfin.libraries = {
      Movies.paths = lib.mkForce [ "${mediaDir}/movies" ];
      Shows.paths = lib.mkForce [ "${mediaDir}/tv" ];
    };
    recyclarr = {
      enable = true;
      config = {
        # French TRaSH quality profiles: VOSTFR is the Seerr default and VF is
        # the alternative. VFF/VF2 score above VFQ for VF requests.
        radarr.radarr = {
          quality_definition.type = "movie";
          quality_profiles = lib.mkForce [
            {
              trash_id = "1addc08c4232bc2617684d517df15f75"; # [French VOSTFR] HD Bluray + WEB
              name = "VOSTFR 1080p";
              reset_unmatched_scores.enabled = true;
            }
            {
              trash_id = "500ecc23572575511fd81893777d1e06"; # [French MULTi.VF] HD Bluray + WEB
              name = "VF 1080p";
              reset_unmatched_scores.enabled = true;
            }
          ];
          custom_formats = [
            {
              trash_ids = [
                "404c08fd0bd67f39b4d8e5709319094e" # VFF
                "29b5f7b1a5f20f64228786c3ab1bdc7d" # VF2
              ];
              assign_scores_to = [
                {
                  name = "VF 1080p";
                  score = 101;
                }
              ];
            }
          ];
        };
        sonarr.sonarr = {
          quality_profiles = lib.mkForce [
            {
              trash_id = "b34c968f58433a38e0e690d42a1dc37e"; # [French VOSTFR] HD Bluray + WEB (1080p)
              name = "VOSTFR 1080p";
              reset_unmatched_scores.enabled = true;
            }
            {
              trash_id = "58e8dc75731040612dd6f4ac0676bfd7"; # [French MULTi.VF] HD Bluray + WEB (1080p)
              name = "VF 1080p";
              reset_unmatched_scores.enabled = true;
            }
          ];
          custom_formats = [
            {
              trash_ids = [
                "2c29a39a4fdfd6d258799bc4c09731b9" # VFF
                "34789ec3caa819f087e23bbf9999daf7" # VF2
              ];
              assign_scores_to = [
                {
                  name = "VF 1080p";
                  score = 101;
                }
              ];
            }
          ];
        };
      };
    };
    torrentClients.qbittorrent = {
      enable = true;
      password._secret = secretPath "media-qbittorrent-password";
      serverConfig.Preferences.WebUI = {
        Address = "127.0.0.1";
        # qBittorrent is loopback-only; Arr clients connect from localhost.
        LocalHostAuth = false;
      };
    };
  };

  services.qbittorrent.profileDir = "${stateDir}/qbittorrent";
  services.bazarr = {
    enable = true;
    dataDir = "${stateDir}/bazarr";
    openFirewall = false;
    settings = {
      general = {
        ip = "127.0.0.1";
        use_radarr = true;
        use_sonarr = true;
      };
      radarr = {
        ip = "127.0.0.1";
        port = config.nixflix.radarr.config.hostConfig.port;
        apikey._secret = secretPath "media-radarr-api";
      };
      sonarr = {
        ip = "127.0.0.1";
        port = config.nixflix.sonarr.config.hostConfig.port;
        apikey._secret = secretPath "media-sonarr-api";
      };
    };
  };
  users.users.bazarr.extraGroups = [ group ];

  networking.interfaces.lo.ipv4.addresses = [
    {
      address = seerrWebAddress;
      prefixLength = 32;
    }
  ];

  # Insert ahead of the generic loopback accept, like the Jellyfin web route:
  # only the local connector and host services may reach Seerr on TCP 5055.
  networking.firewall.extraCommands = ''
    iptables -I nixos-fw 1 -d ${seerrWebAddress} -j DROP
    iptables -I nixos-fw 1 -i lo -d ${seerrWebAddress} -p tcp --sport ${seerrPort} -m conntrack --ctstate ESTABLISHED -j ACCEPT
    iptables -I nixos-fw 1 -i lo -d ${seerrWebAddress} -p tcp --dport ${seerrPort} -j ACCEPT
  '';

  systemd.services.seerr = {
    requires = [
      "network-addresses-lo.service"
      "firewall.service"
    ];
    after = [
      "network-addresses-lo.service"
      "firewall.service"
    ];
  };

  # Keep the physical library roots non-empty so Jellyfin persists them and
  # Radarr's update notifications can trigger a library refresh.
  systemd.tmpfiles.settings."20-nixflix-library-placeholders" =
    lib.genAttrs [ "${mediaDir}/movies/.ignore" "${mediaDir}/tv/.ignore" ]
      (_: {
        f = {
          mode = "0644";
          inherit user group;
          argument = ".ignore";
        };
      });
}
