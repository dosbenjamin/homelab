# Raspberry Pi 4 host configuration.
#
# Host-specific hardware, network and identity settings live here; reusable
# modules remain host-independent.
_: {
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
  networking.firewall.enable = true;

  # Temporary SSH provisioning on the private LAN until M3 configures Access
  # for Infrastructure and a tested break-glass path.
  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  users.mutableUsers = false;
  users.users.benjamin = {
    isNormalUser = true;
    description = "Benjamin";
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

  time.timeZone = "Europe/Brussels";
  i18n.defaultLocale = "en_US.UTF-8";
}
