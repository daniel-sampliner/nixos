# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  config,
  lib,
  pkgs,
  ...
}:
{
  systemd.services.tailscaled.serviceConfig.ExecStart = [
    ""
    "${config.services.tailscale.package}/bin/tailscaled --state=/var/lib/tailscale/tailscaled.state --socket=/run/tailscale/tailscaled.sock --port=\${PORT} $FLAGS"
  ];

  systemd.services.tailscaled-autoconnect = {
    after = [ "systemd-creds-sops.socket" ];
    requires = [ "systemd-creds-sops.socket" ];

    serviceConfig.LoadCredential = [
      ''nixos-storage\\\\x2dapps-tailscale.sops:${config.services.systemd-creds-sops.socket}''
    ];
  };

  services.tailscale = {
    enable = true;

    authKeyFile = ''/run/credentials/tailscaled-autoconnect.service/nixos-storage\\x2dapps-tailscale.sops'';
    extraUpFlags = [ "--advertise-tags=tag:home,tag:server,tag:storage" ];

    package =
      pkgs.runCommand "tailscaled-iptables-legacy" { nativeBuildInputs = [ pkgs.makeBinaryWrapper ]; }
        ''
          mkdir $out
          ln -s ${pkgs.tailscale}/* $out

          rm $out/bin
          mkdir $out/bin
          ln -s ${pkgs.tailscale}/bin/* $out/bin
          rm $out/bin/tailscaled

          makeWrapper ${pkgs.tailscale}/bin/.tailscaled-wrapped $out/bin/tailscaled \
            --prefix PATH : ${
              lib.makeBinPath [
                pkgs.getent
                pkgs.iproute2
                pkgs.shadow
                pkgs.iptables-legacy
              ]
            }
        '';
  };
}
