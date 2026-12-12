// Starts the local model server on demand. When the active model talks to 127.0.0.1:8080 / localhost:8080
// and /health does not answer, run `<launcher> --dry-run` (refuse if it warns about VRAM), then
// `<launcher> --background`, and wait for /health. One fast health probe when the server is already up.
//
// Launcher: $LOCAL_LLM_LAUNCH (a command, e.g. "ia"), else `python3 $RX7900_REPO/scripts/launch.py`;
// with neither set the extension stays silent. Optional $LOCAL_LLM_REAPER: a command started detached
// after this process launched the server (e.g. an idle reaper). Log: $TMPDIR/pi-local-server.log.
// Remove this file and ./local-server/ to drop it.
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { classifyHealth, ensureServer, isLocalServerUrl, type Deps, type Health, type RunResult } from "./local-server/core.ts";

const BASE_URL = "http://127.0.0.1:8080";
const REPO = process.env.RX7900_REPO;
const LAUNCH = (process.env.LOCAL_LLM_LAUNCH ?? (REPO ? `python3 ${path.join(REPO, "scripts/launch.py")}` : ""))
	.split(" ")
	.filter(Boolean); // shortcut: split on spaces, so no quoted arguments or paths with spaces
const REAPER = (process.env.LOCAL_LLM_REAPER ?? "").split(" ").filter(Boolean);
const LOAD_TIMEOUT_MS = 300_000;
const LOG_FILE = path.join(os.tmpdir(), "pi-local-server.log");

let starting: Promise<unknown> | null = null; // one start at a time per process

function log(msg: string) {
	try {
		fs.mkdirSync(path.dirname(LOG_FILE), { recursive: true });
		fs.appendFileSync(LOG_FILE, `${new Date().toISOString()} [${process.pid}] pi-local ${msg}\n`);
	} catch {}
}

async function health(): Promise<Health> {
	try {
		return classifyHealth((await fetch(`${BASE_URL}/health`, { signal: AbortSignal.timeout(2000) })).status);
	} catch {
		return "down";
	}
}

function run(args: string[], detached: boolean): Promise<RunResult> {
	return new Promise((resolve) => {
		const child = spawn(LAUNCH[0], [...LAUNCH.slice(1), ...args], { detached, stdio: ["ignore", "pipe", "pipe"] });
		let out = "";
		child.stdout.on("data", (d) => (out += d));
		child.stderr.on("data", (d) => (out += d));
		child.on("error", (e) => resolve({ code: -1, out: String(e) }));
		child.on("close", (code) => resolve({ code: code ?? -1, out }));
		if (detached) child.unref();
	});
}

function startReaper() {
	if (REAPER.length) spawn(REAPER[0], REAPER.slice(1), { detached: true, stdio: "ignore" }).unref();
}

async function ensure(ctx: ExtensionContext) {
	if (!LAUNCH.length || !isLocalServerUrl((ctx.model as { baseUrl?: string } | undefined)?.baseUrl)) return;
	if ((await health()) === "ok") return; // fast path: one probe, nothing else
	const say = (msg: string, type: "info" | "error" = "info") => {
		if (ctx.hasUI) {
			ctx.ui.setStatus("local-server", type === "info" ? msg : undefined);
			ctx.ui.notify(msg, type);
		}
	};
	const deps: Deps = {
		health,
		run,
		sleep: (ms) => new Promise((r) => setTimeout(r, ms)),
		now: Date.now,
		startReaper,
		log,
		progress: (m) => say(m),
	};
	starting ??= ensureServer(deps, LOAD_TIMEOUT_MS).finally(() => (starting = null));
	const outcome = (await starting) as Awaited<ReturnType<typeof ensureServer>>;
	if (ctx.hasUI) ctx.ui.setStatus("local-server", undefined);
	if (outcome.state === "error") {
		log(`start failed: ${outcome.message}`);
		say(`Local server unavailable: ${outcome.message}`, "error");
		if (!ctx.hasUI) console.error(`Local server unavailable: ${outcome.message}`);
	} else if (outcome.state === "started") say("Local server ready.");
}

export default function localServer(pi: ExtensionAPI) {
	pi.on("session_start", (_event, ctx) => ensure(ctx));
	// Recovers when the server went down (idle stop, crash) between turns.
	pi.on("before_agent_start", (_event, ctx) => ensure(ctx));
}
