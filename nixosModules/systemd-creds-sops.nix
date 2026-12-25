# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.systemd-creds-sops;
  unitName = "systemd-creds-sops";
in
{
  options.services.systemd-creds-sops = {
    enable = lib.mkEnableOption "systemd-creds-sops";

    dir = lib.mkOption {
      type = lib.types.path;
      description = "Directory containing all sops secrets.";

      default = lib.trivial.pipe ../. [
        (lib.fileset.fileFilter (
          {
            name,
            type,
            hasExt,
            ...
          }:
          type == "regular" && hasExt "sops" || builtins.match ''.*\.sops\.[^.]+'' name != null
        ))

        (
          fileset:
          lib.fileset.toSource {
            root = ../.;
            inherit fileset;
          }
        )
      ];
    };

    pkg = lib.mkOption {
      type = lib.types.package;
      default = pkgs.pkgsExtra.systemd-creds-sops;
      description = "systemd-creds-sops package to use.";
    };

    socket = lib.mkOption {
      type = lib.types.path;
      default = "/run/${unitName}.sock";
      description = "UNIX socket service will listen on.";
      readOnly = true;
    };
  };

  config =
    let
      common = {
        after = [
          "systemd-remount-fs.service"
          "systemd-tmpfiles-setup-dev-early.service"
        ];

        before = [
          "shutdown.target"
          "sysinit-reactivation.target"
          "sysinit.target"
          "systemd-tmpfiles-setup-dev.service"
        ];

        conflicts = [ "shutdown.target" ];
        unitConfig.DefaultDependencies = false;
      };
    in
    lib.mkIf cfg.enable {
      systemd.services.${unitName} = lib.attrsets.recursiveUpdate common {
        environment.SOPS_AGE_SSH_PRIVATE_KEY_FILE = "/etc/ssh/ssh_host_ed25519_key";

        serviceConfig = {
          ExecStart = "${lib.getExe cfg.pkg} -dir ${cfg.dir}";

          DynamicUser = true;
          User = unitName;

          CapabilityBoundingSet = "";
          LockPersonality = true;
          NoNewPrivileges = true;
          PrivateDevices = true;
          PrivateNetwork = true;
          PrivateUsers = "self";
          ProcSubset = "pid";
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectProc = "invisible";
          RestrictAddressFamilies = "AF_UNIX";
          RestrictNamespaces = true;
          RestrictRealtime = true;
          SystemCallArchitectures = "native";
          SystemCallErrorNumber = "EPERM";

          SystemCallFilter = [
            "@system-service"
            "~@privileged @resources @setuid"
          ];

          UMask = "0177";
        };

        unitConfig.RefuseManualStart = true;
      };

      systemd.sockets.${unitName} = common // {
        enable = true;
        listenStreams = [ cfg.socket ];
        socketConfig.SocketMode = "0600";
        wantedBy = [ "sockets.target" ];
      };
    };
}
