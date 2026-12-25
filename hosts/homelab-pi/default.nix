# Raspberry Pi 4 host configuration.
#
# Host-specific hardware, network and identity settings live here; reusable
# modules remain host-independent.
#
# Recorded inventory (2026-12-25):
# - Raspberry Pi 4 Model B Rev 1.1, 4 GiB RAM (3.7 GiB visible, no swap)
# - SD-card boot; Ethernet interface end0 using DHCP
# - 29.7 GiB SD card: mmcblk0p1 30 MiB vfat firmware, mmcblk0p2 29.7 GiB ext4 root
# - NixOS 26.11 (26.11.20261223.a70507a), Linux 6.18.70 aarch64
{
  config,
  lib,
  pkgs,
  ...
}:
{
  system.stateVersion = "26.11";

  # SD-card boot through U-Boot and generic extlinux, using the `sd-card` image
  # variant from the flake (ADR 0006).
  boot.loader.grub.enable = false;
  boot.loader.generic-extlinux-compatible.enable = true;

  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_SD";
    fsType = "ext4";
  };

  networking.hostName = "homelab-pi";
  networking.useDHCP = true;

  # Default-deny inbound firewall. The only recorded storage is the ext4 root
  # on the SD card and the inventory records no swap; no extra mounts, swap or
  # tuning are declared before a workload is measured.
  #
  # Temporary provisioning SSH is exposed only on the private LAN interface
  # end0 until M3 replaces key access with Access for Infrastructure and a
  # tested break-glass path (ADR 0004).
  networking.firewall.enable = true;
  networking.firewall.interfaces.end0.allowedTCPPorts = [ 22 ];

  # Temporary SSH provisioning on the private LAN until M3 configures Access
  # for Infrastructure and a tested break-glass path.
  services.openssh = {
    enable = true;
    openFirewall = false;
    settings = {
      AllowUsers = [ "benjamin" ];
      AuthenticationMethods = "publickey";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitEmptyPasswords = false;
      PermitRootLogin = "no";
      LoginGraceTime = "30s";
      MaxAuthTries = 3;
      X11Forwarding = false;
    };
  };

  users.mutableUsers = false;
  users.users.benjamin = {
    isNormalUser = true;
    description = "Benjamin";
    # Password login stays disabled; administration uses SSH keys until M3
    # introduces short-lived certificates. Break-glass is decided in M3.
    hashedPassword = "!";
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      # Temporary provisioning public key for M1–M3. The private key stays
      # outside Git. Remove this key once Access for Infrastructure is verified.
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAvDy6Ut05k9NBkYnIJKPyB7iv1dH5tkw48vPeVNzBCG homelab-pi-provisioning"
    ];
  };

  # Temporary passwordless sudo for the headless provisioning key. Revisit
  # together with the Access for Infrastructure and break-glass design in M3.
  security.sudo.wheelNeedsPassword = false;

  sops.age = {
    keyFile = "/var/lib/sops-nix/age-key.txt";
    sshKeyPaths = [ ];
  };
  sops.gnupg.sshKeyPaths = [ ];

  sops.secrets.cloudflared-web-token = {
    sopsFile = ../../secrets/cloudflared-web.json;
    format = "binary";
    restartUnits = [ "cloudflared-web.service" ];
  };

  systemd.services.cloudflared-web = lib.mkIf (config.sops.secrets ? cloudflared-web-token) {
    description = "Cloudflare Tunnel for homelab web services";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      DynamicUser = true;
      LoadCredential = "tunnel-token:${config.sops.secrets.cloudflared-web-token.path}";
      ExecStart = "${lib.getExe pkgs.cloudflared} tunnel --no-autoupdate run --token-file %d/tunnel-token";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  # First boot uses LAN provisioning. Secrets are restored before activating
  # the normal host configuration.
  image.modules.sd-card.sops.secrets = lib.mkForce { };

  time.timeZone = "Europe/Brussels";
  i18n.defaultLocale = "en_US.UTF-8";
}
