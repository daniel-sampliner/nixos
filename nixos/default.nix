# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  inputs,
  lib,
  withSystem,
  ...
}:
{
  flake.nixosConfigurations =
    let
      nixosFileset = lib.fileset.difference (lib.fileset.fileFilter (
        { name, type, ... }: name == "configuration.nix" && type == "regular"
      ) ./.) (lib.fileset.maybeMissing ./configuration.nix);

      mkNixosConfiguration =
        system: path: hostName:
        inputs.nixpkgs.lib.nixosSystem {
          modules = [
            ../nixosModules
            inputs.nixpkgs.nixosModules.readOnlyPkgs
            path

            (_: {
              networking = { inherit hostName; };
              nixpkgs.pkgs = withSystem system ({ pkgs, ... }: pkgs);
            })
          ];
        };

      nixoses = lib.trivial.pipe nixosFileset [
        lib.fileset.toList

        (builtins.map (
          path:
          let
            dir = builtins.dirOf path;
            system = import (dir + "/system.nix");
            hostName = builtins.baseNameOf dir;
          in
          lib.attrsets.nameValuePair hostName (mkNixosConfiguration system path hostName)
        ))

        builtins.listToAttrs
      ];
    in
    nixoses;
}
