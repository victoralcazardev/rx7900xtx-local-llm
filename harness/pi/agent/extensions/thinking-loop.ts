// pi-local's thinking telemetry and prior-turn thinking hygiene:
// - Log-only loop detection: notifies when a reasoning block repeats one sentence 4+ times past 3,000 chars,
//   never calling ctx.abort() so the server's thinking_budget_tokens closes </think> gracefully and emits
//   an answer or tool call instead of dropping the turn.
// - Prior-turn thinking strip (B1): drops thinking blocks from completed assistant turns before the last
//   human `role === "user"` message (runs before convertToLlm maps `role === "custom"` reminders to "user"),
//   keeping the active tool-call chain's thinking intact. Set PI_LOCAL_STRIP_PRIOR_THINK=0 to disable.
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
	let tripwireCutIndex: number | null = null;

	pi.on("session_start", () => {
		detector.reset();
		lastStrippedLimit = 0;
		tripwireCutIndex = null;
	});

	pi.on("session_compact", () => {
		lastStrippedLimit = 0;
		if (tripwireCutIndex !== null) tripwireCutIndex = 0;
	});

	pi.on("message_update", (event, ctx) => {
		const e = event.assistantMessageEvent;
		if (e.type === "thinking_start") detector.reset();
		if (e.type !== "thinking_delta") return;
		const hit = detector.push(e.delta);
		if (hit && ctx.hasUI) {
			ctx.ui.notify(
				`Thinking loop (“${hit.sentence}” x${hit.count}) — letting reasoning budget close </think>.`,
				"info",
			);
		}
	});

	pi.on("message_end", (event, ctx) => {
		if (!stripEnabled || tripwireCutIndex !== null) return;
		const badTool = hasEmptyRequiredToolArgs(event.message as any);
		if (!badTool) return;
		tripwireCutIndex = lastStrippedLimit;
		if (ctx.hasUI) {
			ctx.ui.notify(
				`Empty tool-call arguments on ${badTool} — disabling prior-thinking strip for future turns (#3325 guard).`,
				"warning",
			);
		}
	});

	// Omit thinking blocks from completed prior human user turns (shallow copy; never mutates session log).
	pi.on("context", (event) => {
		if (!stripEnabled) return undefined;
		const res = stripPriorThinking(event.messages as any[], { stopAtIndex: tripwireCutIndex });
		lastStrippedLimit = res.limit;
		if (res.changed) return { messages: res.messages };
		return undefined;
	});
}
