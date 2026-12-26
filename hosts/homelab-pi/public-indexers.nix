{
  config,
  ...
}:
let
  # Prowlarr schema names match the display names below.
  publicIndexers = [
    "YTS"
    "Torrent9"
    "The Pirate Bay"
    "LimeTorrents"
  ];
in
{
  # Operator-authorized public and free indexers only: no accounts, API keys or
  # private-tracker credentials. Prowlarr reconciles this exact list and syncs
  # it to the enabled Radarr and Sonarr applications.
  nixflix.prowlarr.config.indexers =
    map (name: { inherit name; }) publicIndexers
    ++ [
      # EZTV answers behind Cloudflare; the shared tag routes it through the
      # local FlareSolverr proxy. Untagged Radarr/Sonarr still receive it.
      {
        name = "EZTV";
        tags = [ "flaresolverr" ];
      }
    ];

  # 1337x is intentionally absent: the Pi's DNS resolves the definition's
  # base URLs to a national block page with a mismatched TLS certificate.
  nixflix.flaresolverr.enable = true;

  # Indexer creation tests EZTV through the FlareSolverr proxy, so wait for the
  # proxy reconciliation to finish before creating indexers.
  systemd.services.prowlarr-indexers = {
    requires = [ "prowlarr-indexer-proxies.service" ];
    after = [ "prowlarr-indexer-proxies.service" ];
  };

  assertions = [
    {
      assertion = config.nixflix.prowlarr.enable;
      message = "public-indexers.nix expects the Nixflix Prowlarr module to be enabled.";
    }
  ];
}
