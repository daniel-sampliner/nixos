# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  coreutils,
  gnused,
  ripgrep,
  writeShellApplication,
}:
writeShellApplication {
  name = "hm-sandbox";

  bashOptions = [
    "errexit"
    "nounset"
  ];

  runtimeInputs = [
    coreutils
    gnused
    ripgrep
  ];

  text = ''
    profile=$(realpath "''${1:?}")
    shift 1

    tmpdir=$(mktemp -d --tmpdir hm-sandbox.XXXXX)
    trap 'rm -rf -- "$tmpdir"' EXIT

    cp -rL -- "$profile/home-files/." "$tmpdir"
    chmod -R u+w "$tmpdir"

    rg -uu -lF "$HOME" "$tmpdir" | xargs -r sed -i "s|$HOME|$tmpdir|g"

    env \
      -u ZDOTDIR \
      -u __HM_SESS_VARS_SOURCED \
      -u __HM_ZSH_SESS_VARS_SOURCED \
      HOME="$tmpdir" \
      PATH="$profile/home-path/bin:$PATH" \
      "$SHELL" -l -i "$@"
  '';
}
