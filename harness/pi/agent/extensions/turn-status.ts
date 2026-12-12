// Live turn info in the footer status: elapsed time while the agent works and a
// "queued" marker while a follow-up message waits (hasPendingMessages). The built-in
// footer already shows cwd, git branch, session name, token stats, cost, context
// percent and the model/thinking level; these are the two pieces it cannot show.
// The indicator appears on turn_start, updates every second, and clears on turn_end,
// session switch or shutdown. Remove this file to restore the stock footer.
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

const KEY = "turn";
const TICK_MS = 1000;

function fmtElapsed(ms: number): string {
	const s = Math.max(0, Math.round(ms / 1000));
	if (s < 60) return `${s}s`;
	return `${Math.floor(s / 60)}m${s % 60}s`;
}

export default function (pi: ExtensionAPI) {
	let timer: NodeJS.Timeout | undefined;
	let startedAt = 0;

	const paint = (ctx: ExtensionContext) => {
		if (ctx.mode !== "tui" || !ctx.hasUI || !startedAt) return;
		const queued = ctx.hasPendingMessages() ? " · queued" : "";
		ctx.ui.setStatus(KEY, `⏱ ${fmtElapsed(Date.now() - startedAt)}${queued}`);
	};

	const stop = (ctx: ExtensionContext | undefined) => {
		if (timer) clearInterval(timer);
		timer = undefined;
		startedAt = 0;
		if (ctx && ctx.mode === "tui" && ctx.hasUI) ctx.ui.setStatus(KEY, undefined);
	};

	pi.on("turn_start", (_event, ctx) => {
		stop(ctx);
		startedAt = Date.now();
		paint(ctx);
		timer = setInterval(() => paint(ctx), TICK_MS);
	});
	pi.on("turn_end", (_event, ctx) => stop(ctx));
	pi.on("session_before_switch", (_event, ctx) => stop(ctx));
	pi.on("session_shutdown", (_event, ctx) => stop(ctx));
}