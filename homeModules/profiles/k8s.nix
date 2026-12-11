# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ pkgs, ... }: {
  home.packages = builtins.attrValues {
    inherit (pkgs)
      dyff
      kube-capacity
      kubectl
      kubectl-neat
      kubectl-view-allocations
      kubespy
      stern
      ;

    inherit (pkgs.pkgsExtra)
      kubectl-completions
      kubeswitch-inits
      ;
  };

  home.sessionVariables = {
    KUBECTL_EXTERNAL_DIFF = "dyff between --omit-header --set-exit-code";
  };

  programs.kubeswitch = {
    enable = true;
    enableBashIntegration = true;
    enableFishIntegration = true;
    enableZshIntegration = false;

    settings = {
      kind = "SwitchConfig";
      version = "v1alpha1";
    };
  };

  programs.zsh.initContent = ''
    autoload -RUk kswitch
  '';
}
