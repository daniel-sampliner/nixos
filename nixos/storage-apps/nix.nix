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

      substituters = [
        "https://daniel-sampliner.cachix.org"
        "https://nix-community.cachix.org"
      ];

      trusted-public-keys = [
        "daniel-sampliner.cachix.org-1:ADAoo+hx2E7R87SB0xQfD8/uYc+zTl0T/emwDJimOUQ="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };
  };
}
