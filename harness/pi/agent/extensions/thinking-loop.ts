// pi-local's thinking telemetry and prior-turn thinking hygiene:
// - Log-only loop detection: notifies when a reasoning block repeats one sentence 4+ times past 3,000 chars,
//   never calling ctx.abort() so the server's thinking_budget_tokens closes </think> gracefully and emits
//   an answer or tool call instead of dropping the turn.
// - Prior-turn thinking strip (B1): drops thinking blocks from completed assistant turns before the last
//   human `role === "user"` message (runs before convertToLlm maps `role === "custom"` reminders to "user"),
//   keeping the active tool-call chain's thinking intact. Set PI_LOCAL_STRIP_PRIOR_THINK=0 to disable.
// - Post-compaction / burst stub: a compaction or a detector hit freezes the strip watermark at the current
//   message count and schedules one strip pass whose last assistant message gets a clean thinking stub, so
//   Qwen4 does not lock into `<think></think>`.
// - Forward-only #3325 tripwire: on `message_end`, if a required-arg tool call ever arrives with empty `{}`
//   arguments, freeze stripping at `lastStrippedLimit` so active/future turns keep thinking while already-stripped
//   older prefix stays byte-identical (KV cache hot); compaction keeps the tripwire latched at 0.
// Pure rules in ./thinking-loop/core.ts; no timers or model calls. Remove this file and ./thinking-loop/ to drop it.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { createDetector, hasEmptyRequiredToolArgs, stripPriorThinking } from "./thinking-loop/core.ts";

export default function (pi: ExtensionAPI) {
	const detector = createDetector();
	const stripEnabled = process.env.PI_LOCAL_STRIP_PRIOR_THINK !== "0";
	let lastStrippedLimit = 0;
	let lastStubIndex: number | null = null;
	let tripwireCutIndex: number | null = null;
	let tripwireStubIndex: number | null | undefined = undefined;
	let epochWatermark = 0;
	let pendingCompactLatch = false;
	let pendingBurstLatch = false;

	pi.on("session_start", () => {
		detector.reset();
		lastStrippedLimit = 0;
		lastStubIndex = null;
		tripwireCutIndex = null;
		tripwireStubIndex = undefined;
		epochWatermark = 0;
		pendingCompactLatch = false;
		pendingBurstLatch = false;
	});

	pi.on("session_tree", () => {
		detector.reset();
		lastStrippedLimit = 0;
		lastStubIndex = null;
		epochWatermark = 0;
		pendingCompactLatch = false;
		pendingBurstLatch = false;
		if (tripwireCutIndex !== null) {
			tripwireCutIndex = 0;
			tripwireStubIndex = null;
		}
	});

	pi.on("session_compact", () => {
		detector.reset();
		lastStrippedLimit = 0;
		lastStubIndex = null;
		epochWatermark = 0;
		pendingCompactLatch = true;
		pendingBurstLatch = false;
		if (tripwireCutIndex !== null) {
			tripwireCutIndex = 0;
			tripwireStubIndex = null;
		}
	});

	pi.on("message_update", (event, ctx) => {
		const e = event.assistantMessageEvent;
		if (e.type === "thinking_start") detector.reset();
		if (e.type !== "thinking_delta") return;
		const hit = detector.push(e.delta);
		if (!hit) return;
		if (stripEnabled && tripwireCutIndex === null) pendingBurstLatch = true;
		if (ctx.hasUI) {
			ctx.ui.notify(
				`Thinking loop (“${hit.sentence}” x${hit.count}) — letting reasoning budget close </think> and scheduling clean-stub strip for next turn.`,
				"info",
			);
		}
	});

	pi.on("message_end", (event, ctx) => {
		if (!stripEnabled || tripwireCutIndex !== null) return;
		const badTool = hasEmptyRequiredToolArgs(event.message as any);
		if (!badTool) return;
		tripwireCutIndex = lastStrippedLimit;
		tripwireStubIndex = lastStubIndex;
		if (ctx.hasUI) {
			ctx.ui.notify(
				`Empty tool-call arguments on ${badTool} — disabling prior-thinking strip for future turns (#3325 guard).`,
				"warning",
			);
		}
	});

	// Omit thinking blocks from completed prior human user turns (shallow copy; never mutates session log).
	// A pending compaction/burst latch freezes the watermark at the current message count for one pass.
	pi.on("context", (event) => {
		if (!stripEnabled) return undefined;
		const msgs = event.messages as any[];
		if (tripwireCutIndex === null && (pendingCompactLatch || pendingBurstLatch)) {
			epochWatermark = msgs.length;
			pendingCompactLatch = false;
			pendingBurstLatch = false;
		}
		const res = stripPriorThinking(msgs, {
			stopAtIndex: tripwireCutIndex,
			minLimit: epochWatermark,
			frozenStubIndex: tripwireStubIndex,
		});
		lastStrippedLimit = res.limit;
		lastStubIndex = res.stubIndex;
		if (res.changed) return { messages: res.messages };
		return undefined;
	});
}
