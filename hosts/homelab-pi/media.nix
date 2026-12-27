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
      # Shared with Jellyfin on the dedicated WARP web address; reachable only
      # through the Cloudflare private route on loopback, never from the LAN.
      bindAddress = "10.201.0.2";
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
          # Keep 1080p preferred but allow smaller 1080p/720p releases as
          # fallbacks; sizes are MB per minute of runtime.
          quality_definition = {
            type = "movie";
            qualities = [
              {
                name = "Bluray-1080p";
                min = 15;
              }
              {
                name = "WEBDL-1080p";
                min = 5;
              }
              {
                name = "WEBRip-1080p";
                min = 5;
              }
              {
                name = "Bluray-720p";
                min = 8;
              }
              {
                name = "WEBDL-720p";
                min = 3;
              }
              {
                name = "WEBRip-720p";
                min = 3;
              }
            ];
          };
          quality_profiles = lib.mkForce [
            {
              trash_id = "1addc08c4232bc2617684d517df15f75"; # [French VOSTFR] HD Bluray + WEB
              name = "VOSTFR 1080p";
              reset_unmatched_scores.enabled = true;
              # 1080p remains first; Bluray/WEB 720p are fallbacks.
              qualities = [
                {
                  name = "Bluray|WEB 1080p";
                  qualities = [
                    "WEBDL-1080p"
                    "WEBRip-1080p"
                    "Bluray-1080p"
                  ];
                }
                {
                  name = "Bluray-720p";
                }
                {
                  name = "WEB 720p";
                  qualities = [
                    "WEBDL-720p"
                    "WEBRip-720p"
                  ];
                }
              ];
            }
            {
              trash_id = "500ecc23572575511fd81893777d1e06"; # [French MULTi.VF] HD Bluray + WEB
              name = "VF 1080p";
              reset_unmatched_scores.enabled = true;
              qualities = [
                {
                  name = "Bluray|WEB 1080p";
                  qualities = [
                    "WEBDL-1080p"
                    "WEBRip-1080p"
                    "Bluray-1080p"
                  ];
                }
                {
                  name = "Bluray-720p";
                }
                {
                  name = "WEB 720p";
                  qualities = [
                    "WEBDL-720p"
                    "WEBRip-720p"
                  ];
                }
              ];
            }
            {
              trash_id = "525bf0513e2ac22fe116e8d7bec0a6b5"; # [French VOSTFR] UHD Bluray + WEB
              name = "VOSTFR 4K";
              reset_unmatched_scores.enabled = true;
              qualities = [
                {
                  name = "Bluray|WEB 2160p";
                  qualities = [
                    "WEBDL-2160p"
                    "WEBRip-2160p"
                    "Bluray-2160p"
                  ];
                }
              ];
            }
            {
              trash_id = "e64b266178c7f70e208f493f00e0e50a"; # [French MULTi.VF] UHD Bluray + WEB
              name = "VF 4K";
              reset_unmatched_scores.enabled = true;
              qualities = [
                {
                  name = "Bluray|WEB 2160p";
                  qualities = [
                    "WEBDL-2160p"
                    "WEBRip-2160p"
                    "Bluray-2160p"
                  ];
                }
              ];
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
                {
                  name = "VF 4K";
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
            {
              trash_id = "d6252dce6af535107ed4b03e68052ae8"; # [French VOSTFR] UHD Bluray + WEB (2160p)
              name = "VOSTFR 4K";
              reset_unmatched_scores.enabled = true;
              qualities = [
                {
                  name = "Bluray|WEB 2160p";
                  qualities = [
                    "WEBDL-2160p"
                    "WEBRip-2160p"
                    "Bluray-2160p"
                  ];
                }
              ];
            }
            {
              trash_id = "68c8b82ad2b7ea1941fce71eb56421c3"; # [French MULTi.VF] UHD Bluray + WEB (2160p)
              name = "VF 4K";
              reset_unmatched_scores.enabled = true;
              qualities = [
                {
                  name = "Bluray|WEB 2160p";
                  qualities = [
                    "WEBDL-2160p"
                    "WEBRip-2160p"
                    "Bluray-2160p"
                  ];
                }
              ];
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
                {
                  name = "VF 4K";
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
