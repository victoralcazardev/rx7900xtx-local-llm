// pi-local's thinking-loop breaker: when the model repeats one sentence 4+ times inside its reasoning, abort
// the generation and, once the run settles, send one steering message telling it to decide. One intervention
// per user message: a second loop is only aborted and reported. Pure rules in ./thinking-loop/core.ts; no
// timers or model calls. Remove this file and ./thinking-loop/ to drop it.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { createDetector, steer, trimLoop } from "./thinking-loop/core.ts";

export default function (pi: ExtensionAPI) {
	const detector = createDetector();
	let intervened = false;
	let pending: string | null = null;

	pi.on("input", (event) => {
		if (event.source !== "extension") { intervened = false; pending = null; }
		return { action: "continue" };
	});

	pi.on("message_update", (event, ctx) => {
		const e = event.assistantMessageEvent;
		if (e.type === "thinking_start") detector.reset();
		if (e.type !== "thinking_delta") return;
		const hit = detector.push(e.delta);
		if (!hit) return;
		ctx.abort();
		if (intervened) {
			if (ctx.hasUI) ctx.ui.notify("Thinking loop again after the nudge: generation stopped. Tell the model what to do.", "warning");
			return;
		}
		intervened = true;
		pending = steer(hit);
		if (ctx.hasUI) ctx.ui.notify(`Thinking loop (“${hit.sentence}” x${hit.count}): stopped, telling the model to decide.`, "warning");
	});

	// Cut looping thinking blocks out of the history sent to the model; healthy ones pass untouched.
	const trimmed = new Map<string, string | null>();
	pi.on("context", (event) => {
		let changed = false;
		for (const m of event.messages as any[]) {
			if (m.role !== "assistant" || !Array.isArray(m.content)) continue;
			for (const part of m.content) {
				if (part.type !== "thinking" || typeof part.thinking !== "string") continue;
				if (!trimmed.has(part.thinking)) trimmed.set(part.thinking, trimLoop(part.thinking));
				const t = trimmed.get(part.thinking);
				if (t !== null && t !== undefined) { part.thinking = t; changed = true; }
			}
		}
		if (changed) return { messages: event.messages };
	});

	// Sent after the aborted run settles, so the new turn starts cleanly.
	pi.on("agent_settled", () => {
		if (!pending) return;
		const content = pending;
		pending = null;
		pi.sendMessage({ customType: "thinking-loop", content, display: false }, { triggerTurn: true });
	});
}
