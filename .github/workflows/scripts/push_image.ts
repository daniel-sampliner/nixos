// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import type { Core, CoreExec } from "./action_helpers.ts";
import fs from "node:fs";
import requireEnv from "./require_env.ts";

function slugify(name: string): string {
  return name.replace(/[^A-Za-z0-9-]+/g, "-").replace(/^-+|-+$/, "");
}

const MAX_STDERR_TAIL = 1024;
const MAX_STDOUT_TAIL = 512;

function boundedTail(text: string, max: number): string {
  if (text.length <= max) return text.trim();
  const sliced = text.slice(-max);
  const first_newline = sliced.indexOf("\n");
  return (first_newline === -1 ? sliced : sliced.slice(first_newline + 1)).trim();
}

function streamSection(label: string, text: string, max: number): string {
  const body = boundedTail(text, max);
  return body ? `${label} (tail):\n${body}` : "";
}

async function getIDTokenWithRetry(core: Core, audience: string, attempts = 5): Promise<string> {
  for (let i = 1; ; i++) {
    try {
      return await core.getIDToken(audience);
    } catch (err) {
      if (i >= attempts || !/50[23]|timeout|connect/i.test(String(err))) throw err;
      const base = Math.min(30000, 2000 * 2 ** i);
      const delay = base * (0.5 + Math.random()); // decorrelate retries across parallel jobs
      core.warning(
        `getIDToken attempt ${i} failed: ${String(err).trim()}; retrying in ${Math.round(delay / 1000)}s`,
      );
      await new Promise((r) => setTimeout(r, delay));
    }
  }
}

export default async (
  container: string,
  publish: boolean,
  { core, exec }: CoreExec,
): Promise<boolean> => {
  if (!container) throw new Error("container not set");
  const installable = `.#containers.entries.${container}`;

  const copy_to = await core.group("build copy-to", async () => {
    const copy_to_out = await exec.getExecOutput("nix", [
      "build",
      "--no-link",
      "--print-out-paths",
      `${installable}.passthru.copyTo`,
    ]);
    return `${copy_to_out.stdout.trim()}/bin/copy-to`;
  });

  const github_ref_name = requireEnv("GITHUB_REF_NAME");
  const github_ref_name_slug = slugify(github_ref_name);

  const repository_eval = await exec.getExecOutput("nix", [
    "eval",
    "--raw",
    `${installable}.meta.repository`,
  ]);
  console.log("");
  const repository = repository_eval.stdout.trim();

  const skopeo_args: string[] = ["--dest-compress-format", "zstd:chunked", "--retry-times", "5"];
  const tags: string[] = [requireEnv("GITHUB_SHA"), github_ref_name_slug];

  const sigstore_params_path = `${requireEnv("RUNNER_TEMP")}/sigstore-params.yaml`;
  if (publish) {
    skopeo_args.push("--sign-by-sigstore", sigstore_params_path);

    const tags_eval = await exec.getExecOutput("nix", [
      "eval",
      "--json",
      `${installable}.meta.tags`,
    ]);
    tags.push(...(JSON.parse(tags_eval.stdout) as string[]));
  }
  console.debug("skopeo_args:", skopeo_args);
  console.debug("tags:", tags);

  let any_failed = false;
  const pushed_tags: string[] = [];
  for (const tag of tags) {
    await core.group(`pushing ${repository}:${tag}`, async () => {
      if (publish) {
        const oidcIDToken = await getIDTokenWithRetry(core, "sigstore");
        fs.writeFileSync(
          sigstore_params_path,
          JSON.stringify({
            fulcio: {
              fulcioURL: "https://fulcio.sigstore.dev",
              oidcMode: "staticToken",
              oidcIDToken,
            },
            rekorURL: "https://rekor.sigstore.dev",
          }),
          "utf8",
        );
      }

      const push_args = [...skopeo_args, `docker://${repository}:${tag}`];
      const push = await exec.getExecOutput(copy_to, push_args, { ignoreReturnCode: true });
      if (push.exitCode !== 0) {
        any_failed = true;
        core.error(
          [
            `failed to push ${tag}`,
            streamSection("stderr", push.stderr, MAX_STDERR_TAIL),
            streamSection("stdout", push.stdout, MAX_STDOUT_TAIL),
            `command: ${[copy_to, ...push_args].join(" ")}`,
            `exit code: ${push.exitCode}`,
          ]
            .filter(Boolean)
            .join("\n"),
        );
      } else {
        pushed_tags.push(`${repository}:${tag}`);
      }
    });
  }

  if (pushed_tags.length > 0) {
    core.summary.addHeading("pushed tags", 2);
    core.summary.addList(pushed_tags);
    await core.summary.write();
  }

  return !any_failed;
};
