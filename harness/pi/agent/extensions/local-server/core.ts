// Pure core of the local-server extension (local-server.ts): which models qualify, the VRAM refusal, and
// the start-and-wait flow with every side effect injected (`<launcher> --dry-run`, `--background`, /health).
//
// No imports on purpose: the tests run it with `node` (type stripping),
// local-server.ts loads it through jiti, and the directory has no index file, so pi's extension
// discovery skips it.

export type Health = "ok" | "loading" | "down";
export interface RunResult { code: number; out: string }
export interface Deps {
	health(): Promise<Health>;
	run(args: string[], detached: boolean): Promise<RunResult>; // runs `<launcher> <args>`
	sleep(ms: number): Promise<void>;
	now(): number;
	startReaper(): void; // optional detached helper; only called when this process launched the server
	log(msg: string): void;
	progress(msg: string): void;
}
// Runs `<cmd> <args>` and collects its output. Resolves on "exit", not "close": a launcher that leaves a
// background child holding the inherited pipes (launch.py's GPU watcher) would otherwise never resolve.
type Spawn = (cmd: string, args: string[], opts: object) => any;
export function makeRun(spawn: Spawn, cmd: string[]) {
	return (args: string[], detached: boolean): Promise<RunResult> =>
		new Promise((resolve) => {
			const child = spawn(cmd[0], [...cmd.slice(1), ...args], { detached, stdio: ["ignore", "pipe", "pipe"] });
			let out = "";
			child.stdout.on("data", (d: unknown) => (out += d));
			child.stderr.on("data", (d: unknown) => (out += d));
			child.on("error", (e: unknown) => resolve({ code: -1, out: String(e) }));
			child.on("exit", (code: number | null) => setImmediate(() => resolve({ code: code ?? -1, out }))); // let pending output land
			if (detached) child.unref();
		});
}

export type Outcome = { state: "up" | "started" } | { state: "error"; message: string };

// Only the one local llama-server (:8080) is ours to start; any other baseUrl is left alone.
export function isLocalServerUrl(baseUrl: unknown): boolean {
	if (typeof baseUrl !== "string") return false;
	try {
		const u = new URL(baseUrl);
		return (u.hostname === "127.0.0.1" || u.hostname === "localhost") && u.port === "8080";
	} catch {
		return false;
	}
}

export function classifyHealth(status: number | null): Health {
	if (status !== null && status >= 200 && status < 300) return "ok";
	return status === 503 ? "loading" : "down";
}

/** Starts the server if /health does not answer, then waits up to `timeoutMs` for it. */
export async function ensureServer(d: Deps, timeoutMs: number): Promise<Outcome> {
	if ((await d.health()) === "ok") return { state: "up" };
	const dry = await d.run(["--dry-run"], false);
	if (dry.code !== 0) return { state: "error", message: `launcher --dry-run failed: ${dry.out.trim()}` };
	if (/WARNING: less than/i.test(dry.out)) {
		const vram = dry.out.match(/VRAM: .*/)?.[0] ?? "";
		return { state: "error", message: `GPU busy, not loading the model (${vram}). Free the GPU or start the server by hand.` };
	}
	d.log("server down: running launcher --background");
	d.progress("local server down, starting it…");
	const bg = await d.run(["--background"], true);
	const launched = bg.code === 0;
	// A launcher may refuse when a server process already exists (e.g. still loading): not an error.
	if (!launched && !/already running/i.test(bg.out)) {
		return { state: "error", message: `launcher --background failed: ${bg.out.trim()}` };
	}
	d.log(bg.out.trim().split("\n").pop() ?? "");
	const deadline = d.now() + timeoutMs;
	while (d.now() < deadline) {
		if ((await d.health()) === "ok") {
			d.log("server healthy");
			if (launched) d.startReaper();
			return { state: "started" };
		}
		await d.sleep(1000);
	}
	return { state: "error", message: `server not healthy after ${Math.round(timeoutMs / 1000)}s; see the launcher log (scripts/launch.py: _tmp/logs/)` };
}
