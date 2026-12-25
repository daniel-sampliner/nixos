// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import type { CoreExec } from "./action_helpers.ts";

type Installables = { ctrs: string; homes: string; nixoses: string };

export default async (installables: Installables, { core, exec }: CoreExec): Promise<void> => {
  await Promise.all(
    Object.entries(installables).map(([output, installable]) =>
      setOutputToAttrNames(output, installable, { core, exec }),
    ),
  );
};

async function setOutputToAttrNames(
  output: string,
  installable: string,
  { core, exec }: CoreExec,
): Promise<void> {
  const ret = await exec.getExecOutput("nix", [
    "eval",
    "--json",
    installable,
    "--apply",
    "builtins.attrNames",
  ]);
  const names: unknown = JSON.parse(ret.stdout);
  if (!Array.isArray(names) || names.length === 0)
    throw new Error(`nix eval ${installable} had no output`);
  core.setOutput(output, JSON.stringify(names));
}
