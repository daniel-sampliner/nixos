# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }: {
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
}
