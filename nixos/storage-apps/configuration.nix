# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  lib,
  modulesPath,
  ...
}:

{
  imports = [
    "${modulesPath}/virtualisation/lxc-container.nix"
    ./netdata
  ];

  documentation.info.enable = true;
  documentation.nixos.enable = true;

  nix = {
    channel.enable = false;
    gc.automatic = true;
    optimise.automatic = true;

    registry.nixpkgs.to = {
      type = "path";
      path = lib.mkForce config.nixpkgs.flake.source;
    };

    settings = {
      auto-optimise-store = true;

      experimental-features = [
        "flakes"
        "nix-command"
      ];

      extra-ignored-acls = [
        "system.posix_acl_access"
        "system.posix_acl_default"
        "system.richacl"
      ];
    };
  };

  networking = {
    dhcpcd.enable = false;
    firewall.enable = false;
    useDHCP = false;
    useHostResolvConf = false;
  };

  services.getty.helpLine = lib.mkForce "";
  services.userborn.enable = true;
  services.systemd-creds-sops.enable = true;

  systemd.network = {
    enable = true;
    networks."50-eth0" = {
      matchConfig.Name = "eth0";
      networkConfig.DHCP = "yes";
      linkConfig.RequiredForOnline = "routable";
    };
  };

  system.stateVersion = "26.11";
  users.mutableUsers = false;

  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF649mR9NByuEdfgqZqrngU7P0FXmU5Im+k/hodAbIwe openpgp:0x56F479D0"
  ];
}
