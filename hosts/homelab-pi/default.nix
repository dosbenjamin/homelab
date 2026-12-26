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
let
  infrastructureAddress = "10.201.0.1";
  infrastructureEnabled = config.sops.secrets ? cloudflared-homelab-pi-token;
  infrastructureCA = pkgs.writeText "cloudflare-infrastructure-ca.pub" ''
    ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBFtBfbPegfkA+ze2MhEU0fGyQCd/qVy3me/WccAF6DuRewwajEdZgYjb0U+ICC02TU6aKQ2hLUqiKG5Gfq30o5Q= open-ssh-ca@cloudflareaccess.org
  '';

in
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
  networking.interfaces.lo = lib.mkIf infrastructureEnabled {
    useDHCP = false;
    ipv4.addresses = [
      {
        address = infrastructureAddress;
        prefixLength = 32;
      }
    ];
  };

  # Default-deny inbound firewall. The only recorded storage is the ext4 root
  # on the SD card and the inventory records no swap; no extra mounts, swap or
  # tuning are declared before a workload is measured.
  #
  networking.firewall.enable = true;
  # Insert ahead of the generic loopback accept. Replies to the local SSH
  # connection have the same destination address and an ephemeral port.
  networking.firewall.extraCommands = lib.mkIf infrastructureEnabled ''
    iptables -I nixos-fw 1 -d ${infrastructureAddress} -j DROP
    iptables -I nixos-fw 1 -i lo -d ${infrastructureAddress} -p tcp --sport 22 -m conntrack --ctstate ESTABLISHED -j ACCEPT
    iptables -I nixos-fw 1 -i lo -d ${infrastructureAddress} -p tcp --dport 22 -j ACCEPT
  '';

  services.openssh = {
    enable = true;
    openFirewall = false;
    listenAddresses = lib.mkIf infrastructureEnabled [
      {
        addr = infrastructureAddress;
        port = 22;
      }
    ];
    extraConfig = lib.mkIf infrastructureEnabled ''
      Match LocalAddress ${infrastructureAddress}
        TrustedUserCAKeys ${infrastructureCA}
        AuthorizedKeysFile none
        DisableForwarding yes
    '';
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
  # The NixOS lockout check does not recognize SSH CA authentication.
  users.allowNoPasswordLogin = infrastructureEnabled;
  users.users.benjamin = {
    isNormalUser = true;
    description = "Benjamin";
    hashedPassword = "!";
    extraGroups = [ "wheel" ];
  };

  # Administration uses the Access identity and the wheel group.
  security.sudo.wheelNeedsPassword = false;

  sops.age = {
    keyFile = "/var/lib/sops-nix/age-key.txt";
    sshKeyPaths = [ ];
  };
  sops.gnupg.sshKeyPaths = [ ];

  sops.secrets.cloudflared-homelab-pi-token = {
    sopsFile = ../../secrets/cloudflared-homelab-pi.json;
    format = "binary";
    restartUnits = [ "cloudflared-homelab-pi.service" ];
  };

  systemd.services.cloudflared-homelab-pi = lib.mkIf infrastructureEnabled {
    description = "Cloudflare Tunnel for homelab private web and administration";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    # Pull in the address even when network.target is already active.
    requires = [
      "network-addresses-lo.service"
      "firewall.service"
    ];
    after = [
      "network-online.target"
      "network-addresses-lo.service"
      "firewall.service"
    ];
    serviceConfig = {
      DynamicUser = true;
      LoadCredential = "tunnel-token:${config.sops.secrets.cloudflared-homelab-pi-token.path}";
      ExecStart = "${lib.getExe pkgs.cloudflared} tunnel --no-autoupdate run --token-file %d/tunnel-token";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  systemd.services.sshd = lib.mkIf infrastructureEnabled {
    requires = [ "network-addresses-lo.service" ];
    after = [ "network-addresses-lo.service" ];
  };

  # The provisioning image accepts key-based SSH at the current LAN address.
  # Restore the host identity before activating the Access-only configuration.
  image.modules.sd-card = {
    sops.secrets = lib.mkForce { };
    networking.firewall.interfaces.end0.allowedTCPPorts = [ 22 ];
    users.users.benjamin.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAvDy6Ut05k9NBkYnIJKPyB7iv1dH5tkw48vPeVNzBCG homelab-pi-provisioning"
    ];
  };

  time.timeZone = "Europe/Brussels";
  i18n.defaultLocale = "en_US.UTF-8";
}
