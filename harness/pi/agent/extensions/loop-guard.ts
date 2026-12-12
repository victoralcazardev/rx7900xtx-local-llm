// pi-local's loop guard for small models: warns the model once (hidden message) when it repeats the same
// call, then blocks the next repeat and tells the user. Pure rules in ./loop-guard/core.ts; no timers or
// model calls. Remove this file and ./loop-guard/ to drop it.
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { blockReason, callId, createGuard, steer } from "./loop-guard/core.ts";

export default function (pi: ExtensionAPI) {
	const guard = createGuard();

	pi.on("input", (event) => {
		if (event.source !== "extension") guard.reset();
		return { action: "continue" };
	});

	pi.on("tool_call", (event, ctx) => {
		if (!guard.shouldBlock(event.toolName, event.input)) return undefined;
		if (ctx.hasUI) ctx.ui.notify(`Loop guard blocked a repeated call: ${event.toolName}`, "warning");
		return { block: true, reason: blockReason(callId(event.toolName, event.input)) };
	});

	pi.on("tool_result", (event) => {
		const out = event.content.map((c: any) => (c.type === "text" ? c.text : "")).join("");
		const loop = guard.record(event.toolName, event.input, out, !!event.isError);
		if (loop && !loop.escalate)
			pi.sendMessage({ customType: "loop-guard", content: steer(loop), display: false }, { triggerTurn: false });
	});
}
