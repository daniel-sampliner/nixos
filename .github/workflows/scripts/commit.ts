// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import fs from "node:fs/promises";
import requireEnv from "./require_env.ts";
import type { ExecGitHub } from "./action_helpers.ts";

const query = `mutation (
  $githubRepository: String!
  $branchName: String!
  $expectedHeadOid: GitObjectID!
  $commitBody: String,
  $commitHeadline: String!,
  $additions: [FileAddition!]!
) {
  createCommitOnBranch(
    input: {
      branch: {
        repositoryNameWithOwner: $githubRepository
        branchName: $branchName
      }
      expectedHeadOid: $expectedHeadOid
      fileChanges: { additions: $additions }
      message: {
        body: $commitBody
        headline: $commitHeadline
      }
    }
  ) {
    commit {
      url
      oid
    }
  }
}`;

type FileAddition = { path: string; contents: string };
type CommitVariables = {
  githubRepository: string;
  branchName: string;
  expectedHeadOid: string;
  commitHeadline: string;
  commitBody: string;
  additions: FileAddition[];
};
type CommitResult = {
  createCommitOnBranch: { commit: { url: string; oid: string } };
};

async function b64EncodeFile(path: string): Promise<string> {
  const contents = await fs.readFile(path);
  return contents.toString("base64");
}

export default async (
  commit_subject: string,
  { exec, github }: ExecGitHub,
): Promise<CommitResult> => {
  const status = await exec.getExecOutput("git", ["status", "--porcelain=v2"]);

  // porcelain v2 changed-file lines: "1 <XY> <sub> <mH> <mI> <mW> <hH> <hI> <path>".
  // The path is everything after the 8 fixed fields, so it may contain spaces.
  const changed_files = status.stdout
    .split("\n")
    .filter((line) => line.startsWith("1 "))
    .map((line) => line.split(" ").slice(8).join(" "));

  const additions = await Promise.all(
    changed_files.map(async (path) => ({
      path,
      contents: await b64EncodeFile(path),
    })),
  );

  const head = await exec.getExecOutput("git", ["rev-parse", "HEAD"]);

  const variables: CommitVariables = {
    githubRepository: requireEnv("GITHUB_REPOSITORY"),

    branchName: requireEnv("BRANCH"),
    expectedHeadOid: head.stdout.trim(),
    commitHeadline: commit_subject,

    commitBody: await fs.readFile(`${requireEnv("RUNNER_TEMP")}/commit_body`, "utf8"),

    additions,
  };

  const result = await github.graphql<CommitResult>(query, variables);
  return result;
};
