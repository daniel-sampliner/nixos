# SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

{
  reuse,
  runCommand,
  self,
}:
runCommand "reuse-check" { nativeBuildInputs = [ reuse ]; } ''
  cd -- "${self}"
  reuse lint
  touch "$out"
''
