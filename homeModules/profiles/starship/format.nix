# SPDX-FileCopyrightText: 2025, 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{ config, lib, ... }:
let
  cfg = config.programs.starship;
in
{
  programs.starship.settings = lib.mkMerge [
    (builtins.mapAttrs (
      _: v:
      if v ? format then
        {
          format = builtins.replaceStrings [ "via " "with " ] [ "" "" ] v.format;
        }
      else
        v
    ) (lib.importTOML "${cfg.package}/share/starship/presets/no-empty-icons.toml"))

    {
      format =
        "[#](bright-black) $username$hostname$localip$shlvl$directory$singularity$kubernetes$nats$vcsh$fossil_branch$fossil_metrics$jj_bookmark$jj_change$jj_metrics$jj_status$git_branch$git_commit$git_state$git_metrics$git_status$hg_branch$hg_state$pijul_channel\$docker_context$package$bun$c$cmake$cobol$cpp$daml$dart$deno$dotnet$elixir$elm$erlang$fennel$fortran$gleam$golang$gradle$haskell$haxe$helm$java$julia$kotlin$lua$maven$mojo$nim$nodejs$ocaml$odin$opa$perl$php$pulumi$purescript$python$quarto$raku$rlang$red$ruby$rust$scala$solidity$swift$terraform$typst$vlang$vagrant$xmake$zig$buf$guix_shell$nix_shell$conda$pixi$meson$spack$memory_usage$aws$gcloud$openstack$azure$direnv$env_var$mise$crystal$custom$sudo$cmd_duration"
        + "$line_break$jobs$battery$time$status$container$netns$os([: $shell;](white bold))$character";

      cmd_duration.format = "[󱦟 $duration]($style)";
      continuation_prompt = "\${custom.continuation}";
      custom.continuation.format = "([$output;]($style) )";
      hostname.format = "[$hostname]($style) ";
      jj_bookmark.format = "[$symbol](bold blue)[$bookmark(@$remote)$diverged( \\(+$overflow_count others\\))]($style) ";
      kubernetes.format = "[$symbol$context(\\($namespace\\))]($style) ";
      nix_shell.format = "([$symbol$state(\\($name)\\)]($style) )";
      nix_shell.impure_msg = "";
      shell.format = "$indicator";
      shlvl.format = "[$shlvl$symbol]($style)";
      username.format = "[$user]($style)@";
    }
  ];
}
