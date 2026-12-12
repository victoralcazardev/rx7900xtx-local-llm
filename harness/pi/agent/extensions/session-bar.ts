// pi-local's footer: one line instead of the stock two, in the spirit of Gentle Shell's shell bar and
// omp's status line (layout in session-bar/layout.ts). Kept light on purpose: no timers, no git
// worker, no polling. Data is recomputed only on session events; render just paints the cached state
// plus the git branch and the setStatus() texts (turn-status.ts's ⏱) that pi's footerData provides.
// Remove this file to restore the stock footer.
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { truncateToWidth } from "@earendil-works/pi-tui";
import { type BarState, layoutBar } from "./session-bar/layout.ts";

// Percent of the window where pi compacts: contextTokens > window - reserveTokens (settings.json,
// per-model modelOverrides first). Read once per session; unknown → the gauge spans the full window.
function compactAt(ctx: ExtensionContext, window: number): number | undefined {
	try {
		const dir = process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent");
		const c = JSON.parse(readFileSync(join(dir, "settings.json"), "utf8")).compaction ?? {};
		if (c.enabled === false || !ctx.model) return undefined;
		const reserve = c.modelOverrides?.[`${ctx.model.provider}/${ctx.model.id}`]?.reserveTokens ?? c.reserveTokens;
		return typeof reserve === "number" && window > reserve ? ((window - reserve) / window) * 100 : undefined;
	} catch {
		return undefined;
	}
}

function sessionCost(ctx: ExtensionContext): number {
	let total = 0;
	for (const e of ctx.sessionManager.getBranch() as readonly any[]) {
		const cost = e?.type === "message" && e.message?.role === "assistant" ? e.message.usage?.cost?.total : undefined;
		if (typeof cost === "number") total += cost;
	}
	return total;
}

export default function (pi: ExtensionAPI) {
	let state: Omit<BarState, "branch" | "statuses" | "session"> = { cwd: "" };
	let live: ExtensionContext | undefined;
	let requestRender: (() => void) | undefined;

	const refresh = (ctx: ExtensionContext) => {
		if (ctx.mode !== "tui" || !ctx.hasUI) return;
		live = ctx;
		const usage = ctx.getContextUsage();
		const window = usage?.contextWindow ?? ctx.model?.contextWindow;
		state = {
			cwd: ctx.cwd.replace(homedir(), "~"),
			model: ctx.model?.id,
			thinking: ctx.model?.reasoning ? pi.getThinkingLevel() : undefined,
			percent: usage?.percent ?? undefined,
			tokens: usage?.tokens ?? undefined,
			window,
			compactAt: window ? compactAt(ctx, window) : undefined,
			cost: sessionCost(ctx),
		};
		requestRender?.();
	};

	pi.on("session_start", (_e, ctx) => {
		if (ctx.mode !== "tui" || !ctx.hasUI) return;
		ctx.ui.setFooter((tui, theme, footerData) => {
			requestRender = () => tui.requestRender();
			const unsub = footerData.onBranchChange(() => tui.requestRender());
			return {
				dispose() {
					unsub();
					requestRender = undefined;
				},
				invalidate() {},
				render(cols: number): string[] {
					const pieces = layoutBar(
						{
							...state,
							branch: footerData.getGitBranch(),
							session: live?.sessionManager.getSessionName(),
							statuses: [...footerData.getExtensionStatuses().values()].filter(Boolean),
						},
						cols,
					);
					const line = pieces.map(([role, text]) => (role === " " ? text : theme.fg(role as any, text))).join("");
					return [truncateToWidth(line, cols, "…")];
				},
			};
		});
		refresh(ctx);
	});
	for (const ev of ["session_tree", "model_select", "thinking_level_select", "message_end", "turn_end", "session_compact", "session_info_changed"] as const) {
		pi.on(ev as any, (_e: unknown, ctx: ExtensionContext) => refresh(ctx));
	}
}
