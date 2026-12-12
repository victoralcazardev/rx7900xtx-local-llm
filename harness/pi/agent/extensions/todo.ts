// pi-local's todo tool: the same contract as Gentle Shell's (write/add/update/clear/list, statuses,
// optional phase) in a light build — pure core in todo/core.ts, a card above the editor, a hidden
// reminder when the plan goes stale, and the open list re-sent after compaction so it survives it.
// The rules travel in promptGuidelines (pi puts them in the system prompt once, so the prefix stays
// cache-stable); no per-request context rewriting. Remove this file and ./todo/ to drop the tool.
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { Text, truncateToWidth } from "@earendil-works/pi-tui";
import { DETAILS_KEY, STATUSES, type Params, type State, actionable, apply, cardRows, emptyState, listText, openCount, replay } from "./todo/core.ts";

const REMIND_AFTER_TOOL_TURNS = 4;
const status = { type: "string", enum: [...STATUSES], description: "Defaults to pending. blocked: waiting on something outside the list (needs a note); dropped: will not be done, on purpose." };
const PARAMETERS = {
	type: "object",
	additionalProperties: false,
	required: ["action"],
	properties: {
		action: { type: "string", enum: ["write", "add", "update", "clear", "list"], description: "write replaces the whole list; add appends one task; update changes one task by id; clear empties the list; list reports it." },
		tasks: {
			type: "array",
			description: "For write: the complete ordered list. Keep the id of tasks that already exist; omit it for new ones.",
			items: {
				type: "object",
				additionalProperties: false,
				required: ["title"],
				properties: {
					id: { type: "integer", description: "Existing task id to keep." },
					title: { type: "string", description: "Short imperative title, e.g. 'Write the parser'." },
					status,
					note: { type: "string", description: "What is happening now; required for blocked." },
					phase: { type: "string", description: "Optional phase, e.g. 'Phase 2: Wire the CLI'." },
				},
			},
		},
		id: { type: "integer", description: "Task id for update." },
		title: { type: "string", description: "Title for add, or a new title for update." },
		status,
		note: { type: "string", description: "Note for add or update; required for blocked." },
		phase: { type: "string", description: "Phase for add or update." },
	},
};

// Roles from cardRows: a theme colour, optionally "+bold" / "+strike".
const paint = (theme: any, role: string, text: string) => {
	const [fg, ...mods] = role.split("+");
	let out = theme.fg(fg, text);
	if (mods.includes("bold")) out = theme.bold(out);
	if (mods.includes("strike")) out = theme.strikethrough(out);
	return out;
};
// OMP's starburst for Pi's own working loader (Pi's timer drives it; custom frames carry their own colour).
const STAR = ["✶", "✸", "✹", "✺", "✹", "✸"];

export default function (pi: ExtensionAPI) {
	let state: State = emptyState();
	let ui: ExtensionContext["ui"] | undefined;
	let toolTurns = 0;
	let reminded = false;
	let wrote = false;
	let clearNext = false;

	const show = () => {
		if (!ui) return;
		if (!state.tasks.length) return ui.setWidget("todo", undefined);
		ui.setWidget("todo", (_tui, theme) => ({
			invalidate() {},
			render: (width: number) =>
				cardRows(state, 8, width).map((row) => truncateToWidth(row.map(([role, text]) => paint(theme, role, text)).join(""), width, "…")),
		}));
	};
	const hidden = (customType: string, content: string) =>
		pi.sendMessage({ customType, content, display: false }, { triggerTurn: false });

	pi.registerTool({
		name: "todo",
		label: "Todo",
		description: "Plan and track multi-step work. Use write to set the whole list, update to move one task, add for a new one, clear to reset, list to read it back. A large plan groups its tasks into phases.",
		promptSnippet: "Track multi-step work; rewrite the whole list as the plan changes",
		promptGuidelines: [
			"Use todo for work with three or more steps; small tasks need none.",
			"Mark a task in_progress before starting it and done right after its check passed; keep exactly one task in_progress.",
			"Prefer write with the complete list whenever the plan changes; keep the ids of tasks that already exist.",
			"Never mark a task done while tests fail or the work is partial; add a task for the blocker instead.",
			"blocked needs a note naming what it waits for outside the list; tasks the plan made obsolete become dropped, never done.",
		],
		parameters: PARAMETERS as any,
		executionMode: "sequential",
		renderCall: (args, theme) => new Text(theme.fg("toolTitle", `❀ todo · ${(args as Params).action}`), 0, 0),
		renderResult: (result, options, theme) => {
			const text = result.content.map((p) => (p.type === "text" ? p.text : "")).join("\n");
			return new Text(options.expanded ? text : theme.fg("muted", text.split("\n")[0] ?? ""), 0, 0);
		},
		async execute(_id, params) {
			const r = apply(state, params as Params);
			if (!r.error) {
				state = r.state;
				clearNext = false;
				if ((params as Params).action !== "list") (toolTurns = 0), (reminded = false), (wrote = true);
				show();
			}
			return { content: [{ type: "text", text: r.text }], details: { [DETAILS_KEY]: r.state, ...(r.error && { error: r.error }) } };
		},
	});

	pi.on("session_start", (_e, ctx) => {
		const s = replay(ctx.sessionManager.getBranch());
		state = openCount(s) ? s : emptyState(); // a finished list is history, not work
		ui = ctx.hasUI ? ctx.ui : undefined;
		ui?.setWorkingIndicator({ frames: STAR.map((f) => ui!.theme.fg("accent", f)), intervalMs: 130 });
		toolTurns = 0;
		reminded = false;
		show();
	});
	pi.on("agent_start", () => {
		if (clearNext) (state = emptyState()), (clearNext = false), show();
	});
	pi.on("agent_end", () => {
		clearNext = state.tasks.length > 0 && openCount(state) === 0;
	});
	// Small models drift off the plan: after a few tool turns without a todo write, one hidden nudge
	// carrying the list. Appended after the turn, so the request prefix stays cacheable.
	pi.on("turn_end", (e) => {
		const usedTools = e.message.role === "assistant" && e.message.content.some((p) => p.type === "toolCall");
		if (!wrote && usedTools) toolTurns++;
		wrote = false;
		if (!reminded && toolTurns >= REMIND_AFTER_TOOL_TURNS && actionable(state)) {
			reminded = true;
			hidden("todo-reminder", `The todo plan has not been updated for several tool turns. Check it still matches the work and update it. Do not mark work done without verification.\nCurrent todo list:\n${listText(state)}`);
		}
	});
	pi.on("session_compact", () => {
		if (openCount(state)) hidden("todo-state", `Current todo list (kept across compaction):\n${listText(state)}`);
	});
}
