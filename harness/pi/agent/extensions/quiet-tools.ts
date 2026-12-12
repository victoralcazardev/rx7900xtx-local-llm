// Hide tool calls in Gentle Shell's transcript, like omp does: a collapsed call draws zero lines once it
// finishes. While a tool runs, a collapsed call draws one row instead: spinner frame, tool name, short
// argument summary and live elapsed time. Ctrl+O
// (app.tools.expand) shows every call again through the renderer it would have had.
// Only rendering changes; tools run as before. Remove this file and its quiet-tools/ module to restore the
// stock view; GENTLE_TOOL_TIMER=0 turns off just the running row and GENTLE_REDUCE_MOTION=1 just the
// animation.
import type { ExtensionAPI, ToolRenderers } from "@earendil-works/pi-coding-agent";
import { Box, Container, Text } from "@earendil-works/pi-tui";
import {
	elapsedSince,
	type RowSegment,
	type RowTimerState,
	reduceMotion,
	runningRow,
	startClock,
	stopRowTimer,
	syncRowTimer,
	tickMs,
	timerEnabled,
} from "./quiet-tools/running-row.ts";

// Theme keys only: the row recolors itself on a theme change and never carries its own ANSI.
const styles: Record<RowSegment["style"], (theme: any, text: string) => string> = {
	spinner: (theme, text) => theme.fg("accent", text),
	name: (theme, text) => theme.fg("toolTitle", theme.bold(text)),
	args: (theme, text) => theme.fg("muted", text),
	elapsed: (theme, text) => theme.fg("dim", text),
};

export default function (pi: ExtensionAPI) {
	// Rows whose repaint timer is armed, so a session that ends mid-tool leaves no interval behind.
	const running = new Set<RowTimerState>();
	const release = (state: RowTimerState) => {
		stopRowTimer(state);
		running.delete(state);
	};
	pi.on("session_shutdown", () => {
		for (const state of running) stopRowTimer(state);
		running.clear();
	});

	pi.registerToolRenderer((toolName, next) => {
		const base: ToolRenderers | undefined = next();
		// "self" lets an empty component render no lines; the default shell always keeps a padded box.
		const ownsShell = base?.renderShell === "self";
		// Expanded calls get back the colored box the default shell would have drawn.
		const frame = (component: any, ctx: any, theme: any) => {
			if (ownsShell) return component;
			const box = new Box(ctx.outputPad, 0, (t: string) => theme.bg(ctx.isError ? "toolErrorBg" : "toolSuccessBg", t));
			box.addChild(component);
			return box;
		};
		const expandedCall = (args: any, theme: any, ctx: any) =>
			base?.renderCall
				? base.renderCall(args, theme, { ...ctx, lastComponent: undefined })
				: new Text(`${theme.fg("toolTitle", theme.bold(toolName))} ${theme.fg("muted", JSON.stringify(args))}`, 0, 0);
		return {
			renderShell: "self",
			renderCall: (args: any, theme: any, ctx: any) => {
				const state: RowTimerState = ctx.state;
				if (ctx.expanded) {
					release(state);
					return frame(expandedCall(args, theme, ctx), ctx, theme);
				}
				// Nothing until the tool actually starts, and nothing once its final result lands: then the
				// row disappears exactly as it did before this timer existed.
				if (!ctx.executionStarted) {
					// The TUI draws the row once before its tool runs, while the call is still streaming.
					state.pendingRendered = true;
					release(state);
					return new Container();
				}
				// HTML export renders finished calls through this slot with `isPartial: true`; a row that never
				// showed its pre-start phase is not running now.
				if (!state.pendingRendered || !ctx.isPartial || !timerEnabled(process.env)) {
					release(state);
					return new Container();
				}
				const now = Date.now();
				startClock(state, now);
				const segments = runningRow({
					name: toolName,
					args,
					elapsedMs: elapsedSince(state, now),
					reduceMotion: reduceMotion(process.env),
				});
				const text = segments.map((segment) => styles[segment.style](theme, segment.text)).join(" ");
				syncRowTimer(state, true, ctx.invalidate, tickMs(process.env));
				running.add(state);
				return new Text(text, 0, 0);
			},
			renderResult: (result: any, options: any, theme: any, ctx: any) => {
				if (!options.expanded) {
					if (!options.isPartial) release(ctx.state); // a streamed partial must not freeze the running row
					return new Container();
				}
				stopRowTimer(ctx.state);
				if (base?.renderResult) return frame(base.renderResult(result, options, theme, { ...ctx, lastComponent: undefined }), ctx, theme);
				const text = result.content.filter((c: any) => c.type === "text").map((c: any) => c.text).join("\n");
				return frame(new Text(theme.fg("toolOutput", text), 0, 0), ctx, theme);
			},
		};
	});
}
