// Pure pieces of the running tool row: the elapsed text, the
// spinner frame, the one-line argument summary and the repaint timer's lifecycle.
//
// No imports on purpose: tests/quiet-tools.sh runs this file with `node` (type stripping) to check it
// offline, and quiet-tools.ts imports it through jiti like any other extension module. Keep the directory
// free of index.ts/index.js/package.json: pi's extension discovery (pi-coding-agent
// dist/core/extensions/loader.js:663-690, `discoverExtensionsInDir` then `resolveExtensionEntries`) loads a
// subdirectory only through a `pi.extensions` manifest or an index file, and would otherwise skip it.

/**
 * A running duration as `850ms`, `4.2s`, `1m 5s` or `2h 3m`.
 * Adapted from oh-my-pi (MIT, github.com/can1357/oh-my-pi)
 * `packages/tui/src/term/painters/elapsed.ts` (`formatDuration`, "short" form).
 */
export function formatElapsed(ms: number): string {
	const safe = Math.max(0, ms);
	if (safe < 1000) return `${Math.round(safe)}ms`;
	if (safe < 60_000) return `${(safe / 1000).toFixed(1)}s`;
	const total = Math.floor(safe / 1000);
	if (total < 3600) return `${Math.floor(total / 60)}m ${total % 60}s`;
	return `${Math.floor(total / 3600)}h ${Math.floor((total % 3600) / 60)}m`;
}

/** The braille frames pi-tui's own `Loader` uses, so a tool row turns like the rest of the UI. */
export const SPINNER_FRAMES = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];
/** What a running row draws instead of an animation under `GENTLE_REDUCE_MOTION=1`. */
export const STATIC_FRAME = "●";
/** One frame per tick: the frame follows the clock, so a slow repaint never speeds up the animation. */
export const SPINNER_FRAME_MS = 100;
/** Repaint period of a running row: frames plus the live clock. */
export const TICK_MS = 100;
/** Reduce motion only needs the clock, so one repaint a second is enough. */
export const REDUCED_TICK_MS = 1000;
/** Collapsed argument summary, in characters, cut with `...` like pi's own collapsed tool header. */
export const ARG_SUMMARY_CHARS = 60;

export function spinnerFrame(elapsedMs: number, reduced: boolean): string {
	if (reduced) return STATIC_FRAME;
	const index = Math.floor(Math.max(0, elapsedMs) / SPINNER_FRAME_MS) % SPINNER_FRAMES.length;
	return SPINNER_FRAMES[index]!;
}

/** One line for any JSON value: newlines and tabs in a string stay escaped, so it never wraps a row. */
function oneLine(value: unknown): string {
	try {
		const json = JSON.stringify(value);
		return json === undefined ? String(value) : json;
	} catch {
		return String(value);
	}
}

/** `key=value` pairs of a tool call, cut to `limit` characters: the compact half of a running row. */
export function summarizeArgs(args: unknown, limit: number = ARG_SUMMARY_CHARS): string {
	if (args === null || args === undefined) return "";
	const pairs =
		typeof args === "object" && !Array.isArray(args)
			? Object.entries(args as Record<string, unknown>).map(([key, value]) => `${key}=${oneLine(value)}`)
			: [oneLine(args)];
	const text = pairs.join(" ");
	return text.length > limit ? `${text.slice(0, Math.max(0, limit - 3))}...` : text;
}

/** Which theme color a segment of the running row takes; the extension maps each to a theme key. */
export type RowStyle = "spinner" | "name" | "args" | "elapsed";
export type RowSegment = { style: RowStyle; text: string };

/** The running row's parts, in drawing order: spinner, tool name, argument summary, elapsed. */
export function runningRow(input: {
	name: string;
	args: unknown;
	elapsedMs: number;
	reduceMotion: boolean;
	argsLimit?: number;
}): RowSegment[] {
	const segments: RowSegment[] = [
		{ style: "spinner", text: spinnerFrame(input.elapsedMs, input.reduceMotion) },
		{ style: "name", text: input.name },
	];
	const summary = summarizeArgs(input.args, input.argsLimit);
	if (summary) segments.push({ style: "args", text: summary });
	segments.push({ style: "elapsed", text: formatElapsed(input.elapsedMs) });
	return segments;
}

/** The row as plain text; the extension colors each segment before joining. */
export function rowText(segments: RowSegment[]): string {
	return segments.map((segment) => segment.text).join(" ");
}

type Env = Record<string, string | undefined>;

/** `GENTLE_TOOL_TIMER=0` turns off just the running row; every other behaviour stays. */
export function timerEnabled(env: Env): boolean {
	return env.GENTLE_TOOL_TIMER !== "0";
}

/** `GENTLE_REDUCE_MOTION=1` keeps the row but drops the animation for a static glyph. */
export function reduceMotion(env: Env): boolean {
	return env.GENTLE_REDUCE_MOTION === "1";
}

export function tickMs(env: Env): number {
	return reduceMotion(env) ? REDUCED_TICK_MS : TICK_MS;
}

/** Per-row state pi hands to both slots of one tool call (`context.state`). */
export type RowTimerState = {
	/** When the row's clock started: the first render after `executionStarted`. */
	startedAt?: number;
	/** The row was drawn once before its tool started. The TUI always does that (it creates the row while
	 * the call streams); the HTML export calls the renderer only for finished calls, already "started", so
	 * this marker is what keeps a spinner out of exported pages. */
	pendingRendered?: boolean;
	interval?: { unref?: () => void } | number | undefined;
	/** The latest `context.invalidate`; a repaint re-runs the renderer, which replaces it. */
	invalidate?: (() => void) | undefined;
};

export function startClock(state: RowTimerState, now: number): void {
	if (state.startedAt === undefined) state.startedAt = now;
}

export function elapsedSince(state: RowTimerState, now: number): number {
	return state.startedAt === undefined ? 0 : Math.max(0, now - state.startedAt);
}

/**
 * Keep the row's repaint timer in step with its row: start it while a tool runs, stop it the moment the row
 * is no longer running (finished, expanded, or hidden by `GENTLE_TOOL_TIMER=0`). Idempotent, so it can run
 * from every render. `unref` keeps an idle timer from holding the process open.
 */
export function syncRowTimer(state: RowTimerState, active: boolean, invalidate: () => void, intervalMs: number): void {
	state.invalidate = invalidate;
	if (!active) {
		stopRowTimer(state);
		return;
	}
	if (state.interval !== undefined) return;
	const handle = setInterval(() => state.invalidate?.(), intervalMs);
	(handle as { unref?: () => void }).unref?.();
	state.interval = handle;
}

export function stopRowTimer(state: RowTimerState): void {
	if (state.interval === undefined) return;
	clearInterval(state.interval as Parameters<typeof clearInterval>[0]);
	state.interval = undefined;
	state.invalidate = undefined;
}
