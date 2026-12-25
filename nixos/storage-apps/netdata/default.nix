# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, pkgs, ... }: {
  services.netdata.enable = true;

  systemd.services.netdata = {
    after = [ "systemd-creds-sops.socket" ];
    requires = [ "systemd-creds-sops.socket" ];

    serviceConfig = {
      ExecStartPre =
        let
          script = pkgs.writeShellScript "netdata-claim" ''
            set -euo pipefail

            if [[ -f /var/lib/netdata/cloud.d/claimed_id ]]; then
              # Already registered
              exit
            fi

            install() {
              command install -D \
                --group=${config.services.netdata.group} \
                --mode=0640 \
                --owner=root \
                --verbose \
                "$@"
            }

            install \
              "$CREDENTIALS_DIRECTORY"/'nixos-storage\x2dapps-netdata-rooms.sops' \
              /var/lib/netdata/cloud.d/rooms

            install \
              "$CREDENTIALS_DIRECTORY"/'nixos-storage\x2dapps-netdata-token.sops' \
              /var/lib/netdata/cloud.d/token
          '';
        in
        "!${script}";

      LoadCredential = [
        ''nixos-storage\\\\x2dapps-netdata-rooms.sops:${config.services.systemd-creds-sops.socket}''
        ''nixos-storage\\\\x2dapps-netdata-token.sops:${config.services.systemd-creds-sops.socket}''
      ];
    };
  };
}
