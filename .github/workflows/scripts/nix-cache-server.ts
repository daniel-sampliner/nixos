// SPDX-FileCopyrightText: 2026 Daniel Sampliner <samplinerD@gmail.com>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Self-contained module: no node_modules, only Node built-ins. It runs directly
// as a CLI (`node nix-cache-server.ts <socket-path> <cache-directory>`) and
// exports `start()` for importers. `mkdtempDisposable` needs Node 24.

import { Buffer } from "node:buffer";
import { basename, delimiter, resolve } from "node:path";
import { createServer } from "node:http";
import { access, constants, mkdir, mkdtempDisposable, open, rename, stat } from "node:fs/promises";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { StringDecoder } from "node:string_decoder";
import { pathToFileURL } from "node:url";

const BATCH_SIZE = 16;
const IDLE_MS = 5000;
// A flush takes at most this many paths: it bounds the argv size for
// path-info and the time one flush holds `inFlight`.
const MAX_BATCH = BATCH_SIZE * 8;
// Saves run in parallel: each dump-path is a separate nix process holding
// ~41MB, so this bounds memory and open files. Gains flatten past 4.
const SAVE_CONCURRENCY = 4;

let idleTimer: NodeJS.Timeout | null = null;
let inFlight: Promise<void> | null = null;
let shuttingDown = false;
const batch = new Set<string>();

// start() assigns cacheDir before it calls server.listen, and every reader
// below runs after that assignment.
let cacheDir: string | null = null;

interface CommandOutput {
  exitCode: number;
  stdout: string;
  stderr: string;
}

interface CaInfo {
  method: string;
  hash: string;
}

interface PathInfo {
  narSize: number;
  narHash: string;
  deriver?: string | null;
  ca?: CaInfo | null;
  references: string[];
  storeDir: string;
}

async function fileExists(path: string): Promise<boolean> {
  try {
    await stat(path);
    return true;
  } catch {
    return false;
  }
}

// fn must handle its own errors: Promise.all would reject on the first failure
// errors: Promise.all would reject on the first failure while the other saves
// keep running, and that failure would surface as an unhandled rejection.
async function pool<T>(items: T[], limit: number, fn: (item: T) => Promise<void>): Promise<void> {
  const queue = [...items];
  await Promise.all(
    Array.from({ length: Math.min(limit, queue.length) }, async () => {
      while (queue.length > 0) {
        await fn(queue.shift()!);
      }
    }),
  );
}

// Node has no `which(1)`: search PATH for an executable regular file and return
// its absolute path, so `[command]` logs and errors name the resolved binary.
// Rejects when no PATH entry holds one.
async function which(tool: string): Promise<string> {
  for (const dir of (process.env.PATH ?? "").split(delimiter)) {
    if (!dir) continue;
    const candidate = resolve(dir, tool);
    try {
      const info = await stat(candidate);
      if (!info.isFile()) continue;
      await access(candidate, constants.X_OK);
      return candidate;
    } catch {
      // Not in this PATH entry: try the next one.
    }
  }
  throw new Error(`Unable to locate executable file: ${tool}`);
}

// The @actions/exec spawn-failure wording, kept verbatim so readers of the old
// helper's failures still match.
function spawnFailed(toolPath: string, err: unknown): Error {
  const message = err instanceof Error ? err.message : String(err);
  return new Error(
    `There was an error when attempting to execute the process '${toolPath}'. This may indicate the process failed to start. Error: ${message}`,
  );
}

// Local replacement for the injected metadata helper. The live log must stay
// the same: the resolved `[command]` line, stdout on stdout, and stderr on
// stdout too (the injected helper ran with failOnStdErr unset). The two streams
// are still captured separately, so stderr cannot corrupt the JSON that
// runFlush() parses out of stdout.
async function getExecOutput(commandLine: string, args: string[]): Promise<CommandOutput> {
  let toolPath: string;
  try {
    toolPath = await which(commandLine);
  } catch (err) {
    throw spawnFailed(commandLine, err);
  }

  console.log(`[command]${toolPath} ${args.join(" ")}`);
  const child = spawn(toolPath, args, { stdio: ["ignore", "pipe", "pipe"] });

  // A multibyte character can be split across chunks: the decoders hold the
  // partial bytes and release them on end().
  const stdoutDecoder = new StringDecoder("utf8");
  const stderrDecoder = new StringDecoder("utf8");
  let stdout = "";
  let stderr = "";

  child.stdout.on("data", (chunk: Buffer) => {
    stdout += stdoutDecoder.write(chunk);
    process.stdout.write(chunk);
  });
  child.stderr.on("data", (chunk: Buffer) => {
    stderr += stderrDecoder.write(chunk);
    process.stdout.write(chunk);
  });

  // Wait for `close`, not `exit`: it fires after both streams have ended, so
  // every byte is captured. A spawn `error` is followed by `close`, so settle
  // the promise once and ignore the second event.
  return new Promise<CommandOutput>((resolveOutput, reject) => {
    let settled = false;
    child.on("error", (err) => {
      if (settled) return;
      settled = true;
      reject(spawnFailed(toolPath, err));
    });
    child.on("close", (code) => {
      if (settled) return;
      settled = true;
      stdout += stdoutDecoder.end();
      stderr += stderrDecoder.end();
      if (code !== 0) {
        reject(new Error(`The process '${toolPath}' failed with exit code ${code}`));
        return;
      }
      resolveOutput({ exitCode: 0, stdout, stderr });
    });
  });
}

// narinfo knows only `text` and `fixed` (recursive) CA prefixes, so the two
// CppNix methods map one-to-one. Any other method is rejected: a wrong CA line
// is published with the narinfo, and narinfo existence is the cache commit.
const CA_METHOD_PREFIX = new Map([
  ["text", "text"],
  ["nar", "fixed:r"],
]);

// Nix prints hashes in SRI form (`sha256-<base64>`); narinfo accepts the same
// hash in hex (`sha256:<hex>`). Every hash this server publishes is sha256,
// so any other SRI algorithm is rejected rather than decoded into a hash the
// narinfo would mislabel.
// TODO: if sha512 content-addressed paths ever need support, parse the SRI
// instead of hardcoding sha256, and emit `${caPrefix}:${sri.algorithm}:${sri.hex}`
// from the parsed algorithm rather than the literal below.
function sriToHex(sri: string): string {
  const match = sri.match(/^sha256-([A-Za-z0-9+/]+=*)$/);
  if (!match) {
    throw new Error(`not a sha256 SRI hash: ${JSON.stringify(sri)}`);
  }
  return Buffer.from(match[1], "base64").toString("hex");
}

// A store path is `<hash>-<name>`; the first 32 chars are its own hash.
function storePathHash(path: string): string | null {
  return basename(path).match(/^[0-9a-z]{32}/)?.[0] ?? null;
}

// Why the narinfo is assembled here instead of by `nix copy --to file://$dir`:
// CppNix's binary-cache uploader refuses a narinfo whose references have no
// narinfo in the destination yet (binary-cache-store.cc, uploadNarInfo), so any
// partial path set fails, and the copy then drags the whole closure along —
// including the parts substitutable from upstream, which grew the homes cache
// to ~8 GiB. Substitution readers impose no such constraint: a narinfo needs
// only StorePath, NarHash, URL and NarSize, References may point outside the
// cache, and a trusted cache (?trusted=1 in CACHE_URL) accepts unsigned
// entries. So each entry is built from `nix path-info` metadata plus a
// `nix store dump-path` nar, which keeps the cache to the paths actually built.
class NarInfo {
  storePath: string;
  url: string;
  narHash: string;
  narSize: number;
  references: string[];
  deriver: string;
  ca: string | null;

  constructor(path: string, { narSize, narHash, deriver, ca, references, storeDir }: PathInfo) {
    // Validation boundary: nothing below is derived, assigned, or written until
    // every field the narinfo prints has been accepted.
    if (!path) {
      throw new Error("invalid metadata: empty path-info key");
    }
    // A positive safe integer is the only value that interpolates into
    // FileSize:/NarSize: as a plain decimal byte count. A coercive comparison
    // instead accepts strings, fractions, NaN, infinities, and integers past
    // 2^53.
    if (!(Number.isSafeInteger(narSize) && narSize > 0)) {
      throw new Error(
        `invalid metadata for '${path}': narSize ${JSON.stringify(narSize)} is not a positive safe integer`,
      );
    }

    const narHashHex = sriToHex(narHash);
    if (!narHashHex) {
      throw new Error(`invalid metadata for '${path}': narHash decodes to an empty hash`);
    }

    const caPrefix = ca ? CA_METHOD_PREFIX.get(ca.method) : null;
    if (ca && !caPrefix) {
      throw new Error(
        `invalid metadata for '${path}': unsupported ca.method ${JSON.stringify(ca.method)}`,
      );
    }

    this.storePath = `${storeDir}/${path}`;
    this.url = `nar/${narHashHex}.nar`;
    this.narHash = `sha256:${narHashHex}`;
    this.narSize = narSize;
    this.references = references.map((r) => basename(r));
    this.deriver = basename(deriver ?? "");
    // nix accepts hex for the hash, so reuse the same base64 -> hex conversion
    // as narHash above. The table above rejected every method it does not list,
    // so a non-null caPrefix is the whole accepted domain.
    this.ca = ca && caPrefix ? `${caPrefix}:sha256:${sriToHex(ca.hash)}` : null;
  }

  async dump(dir: string): Promise<void> {
    const finalPath = `${dir}/${this.url}`;
    // Existence alone authorizes reuse: the nar is the expensive part, and a
    // retry after a failed narinfo write must not dump it again. Content is
    // not verified (see Known limits).
    if (await fileExists(finalPath)) {
      console.log(`::debug::${finalPath} exists, reuse`);
      return;
    }

    await mkdir(`${dir}/nar`, { recursive: true });
    await using tmpDir = await mkdtempDisposable(`${dir}/nar/tmp`);
    const filePath = `${tmpDir.path}/${this.narHash}.nar`;
    {
      await using file = await open(filePath, "w");

      const cmd = await which("nix");
      const args = ["--offline", "store", "dump-path", this.storePath];

      console.log(`[command]${cmd} ${args.join(" ")}`);
      const child = spawn(cmd, args, { stdio: ["ignore", file.fd, "inherit"] });
      const [code] = (await once(child, "close")) as [number | null];
      if (code !== 0) {
        throw new Error(`\`${cmd} ${args.join(" ")}\` failed with ${code}`);
      }
    }

    await rename(filePath, finalPath);
  }

  async save(dir: string): Promise<void> {
    const filename = `${storePathHash(this.storePath)}.narinfo`;
    // save() is idempotent: a path that a flush already wrote can be re-queued
    // by a client retrying while it was in flight, and re-dumping it is the
    // expensive part. The nar is written before the narinfo, so an existing
    // narinfo implies the nar is in place.
    if (await fileExists(`${dir}/${filename}`)) return;

    await this.dump(dir);
    await mkdir(dir, { recursive: true });
    await using tmpDir = await mkdtempDisposable(`${dir}/tmp`);
    {
      await using file = await open(`${tmpDir.path}/${filename}`, "w");
      let content = `StorePath: ${this.storePath}
URL: ${this.url}
Compression: none
FileHash: ${this.narHash}
FileSize: ${this.narSize}
NarHash: ${this.narHash}
NarSize: ${this.narSize}
References: ${this.references.join(" ")}
`;
      if (this.deriver) content += `Deriver: ${this.deriver}\n`;
      if (this.ca) content += `CA: ${this.ca}\n`;
      await file.writeFile(content, "utf8");
    }
    await rename(`${tmpDir.path}/${filename}`, `${dir}/${filename}`);
  }
}

function takeBatch(): string[] {
  const paths = [];
  for (const path of batch) {
    if (paths.length === MAX_BATCH) break;
    paths.push(path);
    batch.delete(path);
  }
  return paths;
}

// The first item of a batch owns the deadline: later arrivals join the batch
// instead of pushing the flush out, so continuous traffic is still flushed
// within IDLE_MS instead of waiting for BATCH_SIZE to fill.
function scheduleIdleFlush(): void {
  // While shutting down the drain loop calls flush() directly; an armed timer
  // would keep the event loop alive and delay the exit.
  if (shuttingDown) return;
  if (idleTimer) return;
  idleTimer = setTimeout(() => {
    idleTimer = null;
    flush();
  }, IDLE_MS);
}

function requestFlush(): void {
  if (batch.size >= BATCH_SIZE) {
    if (idleTimer) {
      clearTimeout(idleTimer);
      idleTimer = null;
    }
    flush();
  } else {
    scheduleIdleFlush();
  }
}

// Starts a flush, or returns the running flush so the caller can join
// it instead of having its request dropped. Only one flush may run at
// a time: the nix processes and saves would otherwise interleave on
// the same batch and the same tmp directories. Shutdown relies on join
// semantics to await a flush it did not start. Joining does not cover
// items queued after the running flush took its batch; the .finally
// below re-arms the flush for those.
function flush(): Promise<void> {
  if (inFlight) return inFlight;
  if (batch.size === 0) return Promise.resolve();

  inFlight = runFlush().finally(() => {
    inFlight = null;
    // Drain whatever arrived while this flush was running; those requests
    // would otherwise sit in batch until some later request woke it up.
    if (batch.size > 0) requestFlush();
  });
  return inFlight;
}

async function runFlush(): Promise<void> {
  const paths = takeBatch();
  console.log(`::debug::flush() ${paths.length}`);

  try {
    const cmd = "nix";
    const args = ["--offline", "path-info", "--json", "--json-format", "2"];
    args.push(...paths);
    const ret = await getExecOutput(cmd, args);

    const info: Record<string, PathInfo> = JSON.parse(ret.stdout).info ?? {};

    await pool(Object.entries(info), SAVE_CONCURRENCY, async ([path, metadata]) => {
      try {
        const ni = new NarInfo(path, metadata);
        await ni.save(cacheDir!);
      } catch (err) {
        // One bad entry must not abandon the rest of the batch: they were
        // already removed from `batch`, so a lost path is only recovered by
        // the client retrying. Construction is inside this catch on purpose.
        console.error("save failed:", path, err);
      }
    });
  } catch (err) {
    console.error("flush failed:", err);
  }
}

const server = createServer(async (req, res) => {
  console.log(`::debug::req.url: ${req.url}`);
  const url = req.url ?? "";

  // A request that already made it onto a kept-alive socket after the signal
  // must not add work the drain loop is unaware of.
  // The recheck below is the same rule, past the handler's only suspension.
  if (shuttingDown) {
    res.writeHead(503);
    res.end();
    return;
  }
  // The teardown step drains through here and waits for this process to exit:
  // the 202 is the acknowledgement, not the completion. A later SIGINT/SIGTERM
  // takes shutdown()'s second-call path and forces the exit, so the drain has a
  // hard stop behind it. A repeated POST is refused by the guard above.
  if (req.method === "POST" && url === "/shutdown") {
    res.writeHead(202);
    res.end(() => shutdown("POST /shutdown"));
    return;
  }

  const hash = storePathHash(url);
  if (!hash) {
    console.log(`::debug::not a store path: ${url}`);
    res.writeHead(400);
    res.end();
    return;
  }

  const narinfo = `${cacheDir!}/${hash}.narinfo`;
  if (await fileExists(narinfo)) {
    console.log(`::debug::${narinfo} exists`);
    res.writeHead(204);
    res.end();
    return;
  }

  // The cache check above is the handler's only suspension point: a signal can
  // arrive while it is pending, and the drain loop may already have observed an
  // empty queue. Refuse here instead. No `await` may sit between this check,
  // the enqueue, and requestFlush().
  if (shuttingDown) {
    res.writeHead(503);
    res.end();
    return;
  }

  batch.add(url);
  requestFlush();

  console.log(`::debug::${narinfo} create`);
  res.writeHead(202);
  res.end();
  return;
});

// Graceful shutdown: stop accepting new work, then keep flushing until the
// queue is empty. Two entry points: a signal, and POST /shutdown from the
// teardown step. process.exit() is deliberately not called: letting the event
// loop empty flushes buffered stdout, and a second call forces the exit.
async function shutdown(reason: string): Promise<void> {
  if (shuttingDown) {
    console.log(`${reason} again: exiting now`);
    process.exit(1);
  }
  shuttingDown = true;

  // The queue can read empty while a flush is still writing, so report both:
  // the drain loop waits on `inFlight` as well.
  console.log(
    `${reason}: draining ${batch.size} queued path(s)${inFlight ? ", flush in flight" : ""}`,
  );
  server.close();
  server.closeIdleConnections();
  if (idleTimer) {
    clearTimeout(idleTimer);
    idleTimer = null;
  }

  // Drain without waiting for the idle deadline. flush() hands back the running
  // flush or starts one, so this waits for a flush that was already in progress
  // and repeats for whatever that flush left queued.
  while (batch.size > 0 || inFlight) await flush();

  server.closeAllConnections();
  console.log("drained, exiting");
}

// Entrypoint. Resolves with the listening server once the socket is bound. The
// process then stays busy on the listening handle until SIGINT/SIGTERM or
// POST /shutdown drives shutdown() and the event loop drains.
export async function start(sockPath: string, cacheDirArg: string) {
  cacheDir = cacheDirArg;

  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);

  await new Promise<void>((resolve, reject) => {
    const onError = (err: Error) => reject(err);
    server.once("error", onError);
    server.listen(sockPath, () => {
      server.removeListener("error", onError);
      console.log("listening");
      resolve();
    });
  });

  return server;
}

// Direct-execution guard: only `node nix-cache-server.ts <socket-path>
// <cache-directory>` parses arguments and listens. An import gets no side
// effects. A listen failure rejects this top-level await and exits non-zero.
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [sockPath, cacheDirArg, ...extra] = process.argv.slice(2);
  if (!sockPath || !cacheDirArg || extra.length > 0) {
    console.error(
      "Usage: node .github/workflows/scripts/nix-cache-server.ts <socket-path> <cache-directory>",
    );
    process.exitCode = 1;
  } else {
    await start(sockPath, cacheDirArg);
  }
}
