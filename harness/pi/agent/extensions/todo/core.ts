// Pure core of pi-local's todo tool (todo.ts): state, actions, replay and the card rows. It replaces
// the vendored gentle-todo (~7k lines with gentle-pi's profiles and sidebar engine) with the same tool
// contract — action write/add/update/clear/list, statuses, optional phase — so the model, and sessions
// recorded with gentle-todo (details.gentleTodo), keep working.
//
// No imports on purpose: the tests run it with `node` (type stripping), todo.ts loads it
// through jiti, and the directory has no index file, so pi's extension discovery skips it.

export const STATUSES = ["pending", "in_progress", "blocked", "done", "dropped"] as const;
export type Status = (typeof STATUSES)[number];
export interface Task { id: number; title: string; status: Status; note?: string; phase?: string }
export interface State { tasks: Task[]; nextId: number }
export interface Params {
	action: string;
	tasks?: { id?: number; title?: string; status?: string; note?: string; phase?: string }[];
	id?: number;
	title?: string;
	status?: string;
	note?: string;
	phase?: string;
}
export const DETAILS_KEY = "gentleTodo"; // gentle-todo's key: old sessions replay unchanged

const ALIASES: Record<string, Status> = { completed: "done", complete: "done", doing: "in_progress", active: "in_progress", todo: "pending", cancelled: "dropped", canceled: "dropped" };
// Strip control characters so a title cannot paint the terminal.
const clean = (v: unknown) => (typeof v === "string" ? v.replace(/[\u0000-\u001f\u007f-\u009f]/g, " ").replace(/\s+/g, " ").trim() : "");

export const emptyState = (): State => ({ tasks: [], nextId: 1 });
export const openCount = (s: State) => s.tasks.filter((t) => t.status !== "done" && t.status !== "dropped").length;
export const actionable = (s: State) => s.tasks.some((t) => t.status === "pending" || t.status === "in_progress");

function build(input: Params | NonNullable<Params["tasks"]>[number], id: number): Task | string {
	const title = clean(input.title);
	if (!title) return "title is required";
	const raw = clean(input.status).toLowerCase().replace(/[\s-]+/g, "_") || "pending";
	const status = (STATUSES as readonly string[]).includes(raw) ? (raw as Status) : ALIASES[raw];
	if (!status) return `unknown status "${input.status}" (use ${STATUSES.join(", ")})`;
	const note = clean(input.note);
	if (status === "blocked" && !note) return "a blocked task needs a note naming what it waits for";
	const phase = clean(input.phase);
	return { id, title, status, ...(note && { note }), ...(phase && { phase }) };
}

export const listText = (s: State) =>
	s.tasks.length ? s.tasks.map((t) => `[${t.status}] #${t.id} ${t.title}${t.phase ? ` (${t.phase})` : ""}${t.note ? ` — ${t.note}` : ""}`).join("\n") : "No tasks.";

/** Applies one tool call. On error the state is returned unchanged. */
export function apply(s: State, p: Params): { state: State; text: string; error?: string } {
	const fail = (error: string) => ({ state: s, text: `Error: ${error}`, error });
	switch (p.action) {
		case "write": {
			const tasks: Task[] = [];
			let nextId = s.nextId;
			for (const input of p.tasks ?? []) {
				const keep = Number.isInteger(input.id) && input.id! > 0 && !tasks.some((t) => t.id === input.id);
				const id = keep ? input.id! : nextId++;
				nextId = Math.max(nextId, id + 1);
				const t = build(input, id);
				if (typeof t === "string") return fail(t);
				tasks.push(t);
			}
			const state = { tasks, nextId };
			return { state, text: `Todo list written:\n${listText(state)}` };
		}
		case "add": {
			const t = build(p, s.nextId);
			if (typeof t === "string") return fail(t);
			return { state: { tasks: [...s.tasks, t], nextId: s.nextId + 1 }, text: `Added #${t.id} ${t.title} (${t.status})` };
		}
		case "update": {
			const old = s.tasks.find((t) => t.id === p.id);
			if (!old) return fail(`no task #${p.id}`);
			if (p.status === undefined && p.title === undefined && p.note === undefined && p.phase === undefined) return fail("nothing to update: pass status, title, note, or phase");
			const t = build({ title: p.title ?? old.title, status: p.status ?? old.status, note: p.note ?? old.note, phase: p.phase ?? old.phase }, old.id);
			if (typeof t === "string") return fail(t);
			return { state: { ...s, tasks: s.tasks.map((x) => (x.id === t.id ? t : x)) }, text: `#${t.id} ${t.title} → ${t.status}` };
		}
		case "clear":
			return { state: emptyState(), text: `Cleared ${s.tasks.length} tasks` };
		case "list":
			return { state: s, text: listText(s) };
		default:
			return fail(`unknown action "${p.action}" (use write, add, update, clear, or list)`);
	}
}

/** The last successful todo tool result on the branch is the state. */
export function replay(entries: readonly any[]): State {
	let s = emptyState();
	for (const e of entries) {
		const m = e?.type === "message" ? e.message : undefined;
		const d = m?.role === "toolResult" && m.toolName === "todo" && !m.isError ? m.details?.[DETAILS_KEY] : undefined;
		if (d && Array.isArray(d.tasks)) s = { tasks: d.tasks, nextId: d.nextId ?? 1 };
	}
	return s;
}

const GLYPH: Record<Status, [string, string]> = {
	pending: ["○", "muted"],
	in_progress: ["◐", "accent"],
	blocked: ["⊘", "warning"],
	done: ["✓", "success"],
	dropped: ["✗", "dim"],
};

/** Card rows as [role, text] pieces: header, then tasks (phases as dim headings), capped around the
 *  task in progress so a long plan never pushes the editor off screen. */
export function cardRows(s: State, maxRows = 8): [string, string][][] {
	const done = s.tasks.filter((t) => t.status === "done").length;
	const rows: [string, string][][] = [];
	let phase: string | undefined;
	for (const t of s.tasks) {
		if (t.phase && t.phase !== phase) rows.push([["dim", `  ${t.phase}`]]);
		phase = t.phase;
		const [g, role] = GLYPH[t.status];
		const text: [string, string] = [t.status === "done" || t.status === "dropped" ? "dim" : t.status === "in_progress" ? "text" : "muted", t.title];
		rows.push([[role, `  ${g} `], text, ...(t.note && t.status !== "done" ? ([["dim", ` — ${t.note}`]] as [string, string][]) : [])]);
	}
	let shown = rows;
	if (rows.length > maxRows) {
		const cur = rows.findIndex((r) => r[0][1].includes("◐") || r[0][1].includes("○"));
		const start = Math.max(0, Math.min(rows.length - maxRows, (cur < 0 ? rows.length : cur) - 2));
		shown = rows.slice(start, start + maxRows);
		if (start > 0) shown = [[["dim", `  ↑ ${start} more`]], ...shown.slice(1)];
		if (start + maxRows < rows.length) shown = [...shown.slice(0, -1), [["dim", `  ↓ ${rows.length - start - maxRows + 1} more`]]];
	}
	return [[["accent", "❀ Todo "], ["dim", `${done}/${s.tasks.length}`]], ...shown];
}
