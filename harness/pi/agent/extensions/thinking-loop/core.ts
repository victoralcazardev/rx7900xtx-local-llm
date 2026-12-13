// Pure core of pi-local's thinking telemetry and prior-turn thinking hygiene (no imports; node runs it
// with type stripping).
// 1. Loop detector: incremental over one assistant message's thinking deltas; fires once when a normalized
//    sentence (>= MIN_WORDS) repeats REPEATS times past MIN_CHARS. Log-only: graceful closure comes from
//    the server's thinking_budget_tokens ("\n</think>\n\n"), never destructive client ctx.abort().
// 2. Prior-turn thinking strip (B1): omits thinking blocks from completed assistant turns BEFORE the last
//    human `role === "user"` message (matches Qwen4's native `preserve_thinking=false` branch byte-for-byte
//    while preserving active tool-chain thinking and keeping `role === "custom"` injections untouched).
//    After compaction, or when a burst reset leaves no human turn after the last assistant message, that
//    message's thinking is replaced by CLEAN_THINKING_STUB instead of a bare strip, so Qwen4 does not lock
//    into `<think></think>`.
// 3. pi-mono #3325 tripwire: flags any empty-`{}` tool call on tools with required arguments so the
//    extension stops stripping future turns without restoring already-stripped prefix (keeps KV cache hot).
export const REPEATS = 4, MIN_CHARS = 3000, MIN_WORDS = 4;

// Replacement thinking text used when a stripped tail has no human turn after it.
export const CLEAN_THINKING_STUB =
	"Reviewed the compacted context and latest tool output; continuing with the next step.";

// Plain reasoning fields accepted by Pi's openai-completions replay decoder.
const REASONING_SIGNATURE_FIELDS = new Set(["reasoning_content", "reasoning", "reasoning_text"]);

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
// `minLimit` is a frozen epoch watermark so compaction/burst resets keep a stable KV prefix; the last
// thinking-capable assistant message below `limit` keeps a clean stub when no human turn follows it.
// `frozenStubIndex` preserves the exact stub placement when a #3325 tripwire freezes the prefix.
// Never mutates the input array or message objects. Returns `limit` and `stubIndex` so a forward-only
// tripwire freezes the rendered prefix without shifting it on later human turns.
export function stripPriorThinking<T extends { role?: string; content?: unknown }>(
	messages: readonly T[],
	options?: {
		stopAtIndex?: number | null;
		minLimit?: number | null;
		stubText?: string;
		frozenStubIndex?: number | null;
	},
): { messages: T[]; changed: boolean; limit: number; stubIndex: number | null } {
	let lastHumanUser = -1;
	for (let i = messages.length - 1; i >= 0; i--) {
		if (messages[i]?.role === "user") { lastHumanUser = i; break; }
	}
	const watermark = Math.max(0, Math.min(messages.length, options?.minLimit ?? 0));
	const rawLimit = Math.max(lastHumanUser > 0 ? lastHumanUser : 0, watermark);
	const stop = options?.stopAtIndex;
	const limit = stop === null || stop === undefined ? rawLimit : Math.min(rawLimit, Math.max(0, stop));
	if (limit <= 0) return { messages: messages as T[], changed: false, limit: 0, stubIndex: null };

	let hasPriorThinking = false, lastAsstIdx = -1, lastThinkingAsstIdx = -1;
	for (let i = 0; i < limit; i++) {
		const m = messages[i];
		if (m?.role !== "assistant" || !Array.isArray(m.content)) continue;
		lastAsstIdx = i;
		if ((m.content as any[]).some((p: any) => p?.type === "thinking")) {
			hasPriorThinking = true;
			lastThinkingAsstIdx = i;
		}
	}
	const frozenStub =
		stop !== null && stop !== undefined && options?.frozenStubIndex !== undefined
			? (options.frozenStubIndex !== null && options.frozenStubIndex >= 0 && options.frozenStubIndex < limit
				? options.frozenStubIndex
				: null)
			: undefined;

	// Non-thinking models and already-clean history get no synthetic stub unless replaying a frozen prefix.
	if (!hasPriorThinking && (frozenStub === undefined || frozenStub === null)) {
		return { messages: messages as T[], changed: false, limit, stubIndex: null };
	}

	const stubText = options?.stubText ?? CLEAN_THINKING_STUB;
	// A stub is needed when no human turn follows a thinking-capable tail assistant below `limit`,
	// or while a #3325 tripwire freezes the prior stub index against later human turns.
	const stubIndex =
		frozenStub !== undefined
			? frozenStub
			: lastThinkingAsstIdx >= 0 && lastThinkingAsstIdx === lastAsstIdx && lastHumanUser < lastThinkingAsstIdx
				? lastThinkingAsstIdx
				: null;

	let changed = false;
	const out = messages.slice();
	for (let i = 0; i < limit; i++) {
		const m = out[i];
		if (m?.role !== "assistant" || !Array.isArray(m.content)) continue;
		const content = m.content as any[];
		if (stubIndex !== null && i === stubIndex) {
			const firstThink = content.find((p: any) => p?.type === "thinking");
			const thinkingCount = content.reduce((n, p: any) => n + (p?.type === "thinking" ? 1 : 0), 0);
			const sig =
				typeof firstThink?.thinkingSignature === "string" &&
				REASONING_SIGNATURE_FIELDS.has(firstThink.thinkingSignature)
					? firstThink.thinkingSignature
					: "reasoning_content";
			const rest = content.filter((p: any) => p?.type !== "thinking");
			const stubPart = { type: "thinking", thinking: stubText, thinkingSignature: sig };
			const alreadyClean =
				firstThink !== undefined &&
				firstThink === content[0] &&
				thinkingCount === 1 &&
				firstThink.thinking === stubText &&
				firstThink.thinkingSignature === sig &&
				Object.keys(firstThink).length === 3;
			if (alreadyClean) continue;
			out[i] = { ...m, content: [stubPart, ...rest] };
			changed = true;
			continue;
		}
		if (!content.some((p: any) => p?.type === "thinking")) continue;
		out[i] = { ...m, content: content.filter((p: any) => p?.type !== "thinking") };
		changed = true;
	}
	return { messages: changed ? out : (messages as T[]), changed, limit, stubIndex };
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
