# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  lib,
  self,
  ...
}:
{
  perSystem =
    { pkgs, ... }:
    let
      checkSet = lib.filesystem.packagesFromDirectoryRecursive {
        callPackage = file: args: pkgs.callPackage file ({ inherit self; } // args);

        directory = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.fileFilter ({ name, ... }: name != "default.nix") ./.;
        };
      };
    in
    {
      checks = checkSet;
    };
}
