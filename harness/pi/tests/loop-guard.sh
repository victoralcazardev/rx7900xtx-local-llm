#!/usr/bin/env bash
# pi-local loop guard (harness/pi/agent/extensions/loop-guard/core.ts): fires at exactly 4 identical calls+results,
# 3 identical errors, 6 ping-pong cycles; never one before; different args do not trigger; a user message
# resets; a warned call is blocked on its next repeat. Pure core run with node; throwaway dir, offline.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cat >"$t/t.ts" <<EOT
import { createGuard } from "$repo/harness/pi/agent/extensions/loop-guard/core.ts";
let bad = 0;
const ok = (c: boolean, m: string) => { if (!c) { console.error("loop-guard: " + m); bad = 1; } };
const run = (g: any, n: number, f: (i: number) => [string, any, string, boolean]) => {
  const r = []; for (let i = 0; i < n; i++) r.push(g.record(...f(i))); return r;
};
let g = createGuard();
let r = run(g, 4, () => ["read", { path: "a", x: 1 }, "same", false]);
ok(r.slice(0, 3).every((x) => !x) && r[3]?.kind === "same" && !r[3].escalate, "same x4 fires at 4 only");
g = createGuard();
r = run(g, 4, (i) => ["read", { path: "a" }, "out" + i, false]);
ok(r.every((x) => !x), "same call, different results does not fire");
g = createGuard();
r = run(g, 3, () => ["bash", { command: "x" }, "boom", true]);
ok(r.slice(0, 2).every((x) => !x) && r[2]?.kind === "error", "error x3 fires at 3 only");
g = createGuard();
r = run(g, 12, (i) => (i % 2 ? ["b", { q: 1 }, "B", false] : ["a", { q: 1 }, "A", false]));
ok(r.slice(0, 11).every((x) => !x) && r[11]?.kind === "pingpong", "ping-pong fires at 6 cycles only");
g = createGuard();
r = run(g, 12, (i) => ["read", { path: "f" + i }, "same", false]);
ok(r.every((x) => !x), "different args do not trigger");
g = createGuard();
r = run(g, 3, () => ["read", { b: 2, a: 1 }, "same", false]);
r.push(...run(g, 1, () => ["read", { a: 1, b: 2 }, "same", false]));
ok(r[3]?.kind === "same", "arg order is normalized");
g = createGuard();
run(g, 3, () => ["read", { p: 1 }, "same", false]); g.reset();
r = run(g, 3, () => ["read", { p: 1 }, "same", false]);
ok(r.every((x) => !x), "user message resets the count");
g = createGuard();
ok(!g.shouldBlock("read", { p: 1 }), "no block before any warning");
run(g, 4, () => ["read", { p: 1 }, "same", false]);
ok(g.shouldBlock("read", { p: 1 }) && !g.shouldBlock("read", { p: 2 }), "warned call blocked, other args not");
r = run(g, 1, () => ["read", { p: 1 }, "same", false]);
ok(r[0]?.escalate === true, "continuing after the warning escalates");
g.reset();
ok(!g.shouldBlock("read", { p: 1 }), "reset clears the block");
// Changing approach lifts the block: e.g. tests failing 3x, then an edit, then the tests again.
g = createGuard();
run(g, 3, () => ["bash", { c: "npm test" }, "fail", true]);
ok(g.shouldBlock("bash", { c: "npm test" }), "failing test run warned");
run(g, 1, () => ["edit", { p: "a.ts" }, "ok", false]);
ok(!g.shouldBlock("bash", { c: "npm test" }), "a different call clears the warning");
process.exit(bad);
EOT
node "$t/t.ts" || { echo "FAIL pi-local loop guard"; exit 1; }
echo "OK pi-local loop guard"
