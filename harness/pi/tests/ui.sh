#!/usr/bin/env bash
# Pure UI cores of the Pi harness: session-bar layout (fits the width, drops segments when narrow, keeps the
# context gauge) and the todo core (ids, validation, replay). Run with node (type stripping); offline.
set -uo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail=0
check() { "$@" || { echo "FAIL: $*"; fail=1; }; }
# 4. Session bar layout (harness/pi/agent/extensions/session-bar/layout.ts): fits the width, shrinks then drops
# segments when narrow, never drops the context gauge, and fills the gauge toward the compaction point.
cat >"$t/bar.ts" <<EOF
import { layoutBar } from "$repo/harness/pi/agent/extensions/session-bar/layout.ts";
const s = { cwd: "~/src/x", branch: "main", session: "name", model: "local-360k", thinking: "high",
  percent: 12, tokens: 43000, window: 360448, compactAt: 40, statuses: ["T 3s"] };
const txt = (p: [string, string][]) => p.map((x) => x[1]).join("");
const len = (p: [string, string][]) => [...txt(p)].length;
const ok = (c: boolean, m: string) => { if (!c) { console.error("bar: " + m); process.exitCode = 1; } };
const wide = layoutBar(s, 160);
ok(len(wide) === 160 && txt(wide).endsWith("name "), "wide fills the line with the session name right-aligned");
ok(txt(wide).includes("~/src/x ⑂ main") && txt(wide).includes("high") && txt(wide).includes("T 3s"), "wide shows path, branch, thinking, status");
ok(wide.some((p) => p[0] === "thinkingHigh"), "thinking level painted with its theme role");
for (const w of [90, 60, 30]) { const p = layoutBar(s, w); ok(len(p) <= w && txt(p).includes("12% 43k/360k"), "fits " + w + " and keeps ctx"); }
ok(!txt(layoutBar(s, 48)).includes("T 3s") && txt(layoutBar(s, 48)).includes("local-360k"), "statuses drop first when narrow");
const full = layoutBar({ ...s, percent: 40 }, 200).find((p) => p[1].startsWith("━"));
ok(full?.[0] === "error" && full[1].length === 8, "gauge full and red at the compaction point");
ok(txt(layoutBar({ cwd: "~" }, 80)).includes("ctx –"), "unknown context renders a placeholder");
EOF
check node "$t/bar.ts"

# 5. Todo core (harness/pi/agent/extensions/todo/core.ts): the gentle-todo contract — write keeps ids, update
# validates, blocked needs a note, errors leave the state unchanged, replay reads details.gentleTodo.
cat >"$t/todo.ts" <<EOF
import { apply, emptyState, replay, cardRows, openCount } from "$repo/harness/pi/agent/extensions/todo/core.ts";
const ok = (c: boolean, m: string) => { if (!c) { console.error("todo: " + m); process.exitCode = 1; } };
let r = apply(emptyState(), { action: "write", tasks: [{ title: "a", status: "in_progress" }, { title: "b", phase: "P1" }] });
ok(!r.error && r.state.tasks.map((t) => t.id).join() === "1,2" && r.state.nextId === 3, "write numbers tasks");
const s = r.state;
r = apply(s, { action: "update", id: 2, status: "blocked" });
ok(r.error !== undefined && r.state === s, "blocked without note fails and keeps state");
r = apply(s, { action: "update", id: 9, status: "done" });
ok(r.text === "Error: no task #9" && r.state === s, "unknown id fails and keeps state");
r = apply(s, { action: "update", id: 1, status: "completed" });
ok(r.state.tasks[0].status === "done" && openCount(r.state) === 1, "status alias completed -> done");
r = apply(r.state, { action: "write", tasks: [{ id: 2, title: "b2" }, { title: "c" }] });
ok(r.state.tasks.map((t) => t.id).join() === "2,3", "write keeps existing ids and continues numbering");
ok(apply(s, { action: "nope" }).error !== undefined, "unknown action fails");
const entries = [{ type: "message", message: { role: "toolResult", toolName: "todo", details: { gentleTodo: s } } },
  { type: "message", message: { role: "toolResult", toolName: "todo", isError: true, details: { gentleTodo: emptyState() } } }];
ok(replay(entries).tasks.length === 2, "replay takes the last successful todo result");
const txt = (row: [string, string][]) => row.map((p) => p[1]).join("");
ok(txt(cardRows(s)[0]) === " TODO 0/2" && txt(cardRows(s, 8, 40)[0]).length === 40 && txt(cardRows(s, 8, 40)[0]).endsWith("───"), "card header is a rule to the width");
ok(txt(cardRows(s)[2]) === "  ├─ P1 · 0/1" && txt(cardRows(s)[3]) === "  └─────", "spine: a later phase stays folded to its title");
const s2 = apply(s, { action: "update", id: 1, status: "done" }).state;
ok(txt(cardRows(s2)[3]) === "  │  └─ ☐ b" && txt(cardRows(s2).at(-1)!) === "  └─────", "spine: the active phase opens, then the tail");
const half = apply(emptyState(), { action: "write", tasks: [{ title: "x", status: "done" }, { title: "y" }] }).state;
ok(cardRows(half).at(-1)![0][0] === "accent" && cardRows(half).at(-1)!.at(-1)![0] === "dim", "spine paints progress");
const many = apply(emptyState(), { action: "write", tasks: Array.from({ length: 20 }, (_, i) => ({ title: "t" + i, status: i < 15 ? "done" : "pending" })) }).state;
ok(cardRows(many).length === 10 && cardRows(many).some((row) => txt(row).includes("more")), "long plan capped around the open tasks");
ok(cardRows(many).some((row) => txt(row).includes("t15")), "cap keeps the first open task visible");
EOF
check node "$t/todo.ts"

[ $fail -eq 0 ] && echo "OK pi harness ui"
exit $fail
