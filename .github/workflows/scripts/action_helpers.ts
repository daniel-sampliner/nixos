// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Type declarations for the action toolkit objects the workflow scripts receive.
// This module has no runtime exports and is imported only as `import type`,
// so nothing here survives compilation.

export interface ExecOutput {
  exitCode: number;
  stdout: string;
  stderr: string;
}

export interface ExecOptions {
  ignoreReturnCode?: boolean;
}

export interface Exec {
  getExecOutput(commandLine: string, args?: string[], options?: ExecOptions): Promise<ExecOutput>;
  exec(commandLine: string, args?: string[], options?: ExecOptions): Promise<number>;
}

export interface Summary {
  addHeading(text: string, level?: number): void;
  addList(items: string[]): void;
  write(): Promise<unknown>;
}

export interface Core {
  getIDToken(audience?: string): Promise<string>;
  warning(message: string): void;
  error(message: string): void;
  setOutput(name: string, value: string): void;
  group<T>(name: string, fn: () => Promise<T>): Promise<T>;
  summary: Summary;
}

export interface Io {
  mkdirP(path: string): Promise<void>;
  which(tool: string, check?: boolean): Promise<string>;
}

export interface GitHub {
  graphql<T>(query: string, variables: Record<string, unknown>): Promise<T>;
}

export type CoreExec = { core: Core; exec: Exec };
export type ExecGitHub = { exec: Exec; github: GitHub };
export type ExecIo = { exec: Exec; io: Io };
