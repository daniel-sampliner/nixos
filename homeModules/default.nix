# SPDX-FileCopyrightText: 2025, 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ lib, ... }:
{
  imports = lib.trivial.pipe ./. [
    builtins.readDir

    (lib.attrsets.filterAttrs (
      name: type: name != "default.nix" && type == "regular" || type == "directory"
    ))

    (lib.attrsets.mapAttrsToList (name: _: ./. + "/${name}"))
    (builtins.map lib.filesystem.resolveDefaultNix)
  ];
}
