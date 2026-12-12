// Pure core of pi-local's thinking telemetry and prior-turn thinking hygiene (no imports; node runs it
// with type stripping).
// 1. Loop detector: incremental over one assistant message's thinking deltas; fires once when a normalized
//    sentence (>= MIN_WORDS) repeats REPEATS times past MIN_CHARS. Log-only: graceful closure comes from
//    the server's thinking_budget_tokens ("\n</think>\n\n"), never destructive client ctx.abort().
// 2. Prior-turn thinking strip (B1): omits thinking blocks from completed assistant turns BEFORE the last
//    human `role === "user"` message (matches Qwen4's native `preserve_thinking=false` branch byte-for-byte
//    while preserving active tool-chain thinking and keeping `role === "custom"` injections untouched).
// 3. pi-mono #3325 tripwire: flags any empty-`{}` tool call on tools with required arguments so the
//    extension stops stripping future turns without restoring already-stripped prefix (keeps KV cache hot).
export const REPEATS = 4, MIN_CHARS = 3000, MIN_WORDS = 4;

export type Hit = { sentence: string; count: number };

export const REQUIRED_ARG_TOOLS = new Set([
	"read", "edit", "write", "bash", "grep", "find", "ls", "todo",
]);

const normalize = (s: string) => s.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();

export function createDetector() {
	let counts = new Map<string, number>(), tail = "", chars = 0, pending: Hit | null = null, fired = false;
	return {
		reset() { counts = new Map(); tail = ""; chars = 0; pending = null; fired = false; },
		// Feed the next thinking delta; returns the repeated sentence the first time the rule holds.
		push(delta: string): Hit | null {
			if (fired) return null;
			chars += delta.length;
			const parts = (tail + delta).split(/[.!?]+(?=\s)|\n+/);
			tail = parts.pop() ?? "";
			for (const p of parts) {
				const s = normalize(p);
				if (!s || s.split(" ").length < MIN_WORDS) continue;
				const n = (counts.get(s) ?? 0) + 1;
				counts.set(s, n);
				if (n >= REPEATS && (!pending || n > pending.count)) pending = { sentence: s, count: n };
			}
			if (!pending || chars < MIN_CHARS) return null;
			fired = true;
			return pending;
		},
	};
}

// Shallow-copy strip of `thinking` parts from assistant messages before the last human `role === "user"`
// message (runs in pi.on("context") before convertToLlm maps `role === "custom"` injections to "user").
// Never mutates the input array or message objects. Returns `limit` (exclusive index actually stripped)
// so a forward-only tripwire freezes at `limit` — never retroactively stripping the active turn's chain.
export function stripPriorThinking<T extends { role?: string; content?: unknown }>(
	messages: readonly T[],
	options?: { stopAtIndex?: number | null },
): { messages: T[]; changed: boolean; limit: number } {
	let lastHumanUser = -1;
	for (let i = messages.length - 1; i >= 0; i--) {
		if (messages[i]?.role === "user") { lastHumanUser = i; break; }
	}
	if (lastHumanUser <= 0) return { messages: messages as T[], changed: false, limit: 0 };
	const stop = options?.stopAtIndex;
	const limit = stop === null || stop === undefined ? lastHumanUser : Math.min(lastHumanUser, Math.max(0, stop));
	if (limit <= 0) return { messages: messages as T[], changed: false, limit: 0 };

	let changed = false;
	const out = messages.slice();
	for (let i = 0; i < limit; i++) {
		const m = out[i];
		if (m?.role !== "assistant" || !Array.isArray(m.content)) continue;
		if (!m.content.some((p: any) => p?.type === "thinking")) continue;
		const filtered = m.content.filter((p: any) => p?.type !== "thinking");
		out[i] = { ...m, content: filtered };
		changed = true;
	}
	return { messages: changed ? out : (messages as T[]), changed, limit };
}

// Returns the offending tool name if an assistant message calls a required-arg tool with empty `{}` args.
export function hasEmptyRequiredToolArgs(message: { role?: string; content?: unknown } | null | undefined): string | null {
	if (!message || message.role !== "assistant" || !Array.isArray(message.content)) return null;
	for (const part of message.content as any[]) {
		if (part?.type !== "toolCall" || typeof part.name !== "string") continue;
		if (!REQUIRED_ARG_TOOLS.has(part.name)) continue;
		const args = part.arguments;
		if (args === null || args === undefined || typeof args !== "object" || Object.keys(args).length === 0) {
			return part.name;
		}
	}
	return null;
}
