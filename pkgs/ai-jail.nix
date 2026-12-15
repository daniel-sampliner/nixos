# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  bubblewrap,
  curl,
  fetchFromGitHub,
  gitMinimal,
  lib,
  makeBinaryWrapper,
  nix-update-script,
  rustPlatform,
  versionCheckHook,
  writableTmpDirAsHomeHook,
}:
rustPlatform.buildRustPackage (final: {
  pname = "ai-jail";
  version = "3.9.0";

  src = fetchFromGitHub {
    owner = "akitaonrails";
    repo = final.pname;
    tag = "v${final.version}";
    hash = "sha256-afqJ/AB4wfJvZlCOBM2nlItfgYNpDgRGxXdGRxxd+bg=";
  };

  cargoHash = "sha256-w7g6it+A5fI5woM0CTy+6nBWtls/5a1BBwaBVsIIQkQ=";

  nativeBuildInputs = [
    bubblewrap
    makeBinaryWrapper
  ];

  BWRAP_BIN = lib.getExe bubblewrap;
  RUSTFLAGS = "--remap-path-prefix=${builtins.storeDir}=/build";

  nativeCheckInputs = [
    curl
    gitMinimal
    writableTmpDirAsHomeHook
  ];

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  postFixup = ''
    wrapProgram "$out/bin/ai-jail" \
      --set BWRAP_BIN "${final.BWRAP_BIN}"
  '';

  passthru.updateScript = nix-update-script {
    attrPath = final.pname;
    extraArgs = [ "-F" ];
  };

  meta = {
    description = "Sandbox wrapper for AI coding agents";
    homepage = "https://github.com/akitaonrails/ai-jail";
    license = lib.licenses.gpl3Only;
    mainProgram = final.pname;
  };
})
