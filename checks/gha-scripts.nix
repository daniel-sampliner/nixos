# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  fetchPnpmDeps,
  nodejs-slim,
  pnpm,
  pnpmConfigHook,
  self,
  stdenvNoCC,
  typescript-go,
}:
stdenvNoCC.mkDerivation (final: {
  pname = "gha-scripts-check";
  version = "0-unstable";
  src = "${self}/.github/workflows/scripts";

  nativeBuildInputs = [
    nodejs-slim
    pnpm
    pnpmConfigHook
    typescript-go
  ];

  prePnpmInstall = ''
    pnpm config set reporter append-only
  '';

  pnpmDeps = fetchPnpmDeps {
    inherit (final) pname src;
    fetcherVersion = 5;
    hash = "sha256-ATnXyAGsoyq6IprqcxmBjqkviOnTDhzwv9pGNU1Sx0w=";
  };

  buildPhase = ''
    pnpm check
  '';

  installPhase = ''
    touch "$out"
  '';
})
