#!/usr/bin/env bash
# pi-local output cap (harness/pi/agent/extensions/output-cap/core.ts), run with node on the pure core: small
# results pass unchanged, big ones keep exact head/tail lines with a counted notice, the byte cap bites
# on few huge lines, and the spill file holds the full original. Throwaway temp dir; offline.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cat >"$t/t.ts" <<TS
import { cap, capAndSpill } from "$repo/harness/pi/agent/extensions/output-cap/core.ts";
import { readFileSync, writeFileSync } from "node:fs";
const ok = (c: boolean, m: string) => { if (!c) { console.error("output-cap: " + m); process.exitCode = 1; } };
const seq = (n: number) => Array.from({ length: n }, (_, i) => String(i + 1)).join("\n");

ok(cap(seq(250), "/x") === null, "250 short lines pass unchanged");
ok(cap("hello", "/x") === null, "tiny text passes unchanged");

const out = cap(seq(1000), "/tmp/full.log", "use offset/limit")!;
const l = out.split("\n");
ok(l.length === 251, "100 head + notice + 150 tail, got " + l.length);
ok(l[0] === "1" && l[99] === "100", "head lines exact");
ok(l[101] === "851" && l[250] === "1000", "tail lines exact");
ok(/750 lines \(\d+ bytes\) omitted of 1000 lines/.test(l[100]), "notice counts: " + l[100]);
ok(l[100].includes("/tmp/full.log") && l[100].endsWith("use offset/limit]"), "notice path + hint");

const huge = Array.from({ length: 10 }, (_, i) => String(i).repeat(5000)).join("\n");
const hc = cap(huge, "/y")!;
ok(hc.length < 12_000, "byte cap on few huge lines, got " + hc.length);
ok(/omitted of 10 lines/.test(hc) && hc.includes("/y"), "huge-line notice");
ok(hc.startsWith("0".repeat(1000) + "…[+4000 chars]"), "long line clipped");

const spill = "$t/spill.log"; const full = seq(5000);
const r = capAndSpill(full, spill, (p, x) => writeFileSync(p, x), "")!;
ok(readFileSync(spill, "utf8") === full, "spill file holds the full original");
ok(r.includes(spill), "notice names the spill file");
let wrote = false;
ok(capAndSpill("small", "/z", () => { wrote = true; }) === null && !wrote, "small result: no spill");
TS
node "$t/t.ts"
echo "OK pi-local output cap"
