# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  buildGoModule,
}:
buildGoModule (final: {
  pname = "systemd-creds-sops";
  version = "0-unstable";

  src = ./.;
  vendorHash = "sha256-zGFDwzCue/CNWvySIyNbLZhoXceLmkdJDwe4VJ9q+XY=";

  meta.mainProgram = final.pname;
})
