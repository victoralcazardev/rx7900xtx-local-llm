#!/usr/bin/env bash
# pi-local thinking-loop detector (harness/pi/agent/extensions/thinking-loop/core.ts): fires when one normalized
# sentence (>=4 words) occurs 4x in a thinking block past 3000 chars; silent on healthy blocks and on 3
# repeats; reset starts a fresh block. Fixtures are real thinking blocks. Pure core run with node; offline.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cat >"$t/t.ts" <<EOT
import { readFileSync } from "node:fs";
import { createDetector, trimLoop } from "$repo/harness/pi/agent/extensions/thinking-loop/core.ts";
const fx = JSON.parse(readFileSync("$repo/harness/pi/tests/fixtures/thinking-blocks.json", "utf8"));
let bad = 0;
const ok = (c: boolean, m: string) => { if (!c) { console.error("thinking-loop: " + m); bad = 1; } };
// "early" = well before the 8192-token reasoning budget (~32k chars), which backs up paraphrased loops
// feed in 20-char deltas (as a stream would); returns the first hit and the offset it fired at
const feed = (d: any, text: string) => {
  for (let i = 0; i < text.length; i += 20) { const h = d.push(text.slice(i, i + 20)); if (h) return { h, at: i + 20 }; }
  return null;
};
fx.loops.forEach((b: string, i: number) => {
  const r = feed(createDetector(), b);
  ok(!!r && r.h.count >= 4, "loop fixture " + i + " must fire");
  ok(!!r && r.at <= 24000, "loop fixture " + i + " must fire early, got " + r?.at);
  console.log("loop " + i + " (" + b.length + " chars) fired at " + r?.at + ": " + r?.h.sentence + " x" + r?.h.count);
});
fx.healthy.forEach((b: string, i: number) => ok(!feed(createDetector(), b), "healthy fixture " + i + " must stay silent"));
const s = "I should check the config file again. ";
const pad = "x ".repeat(1600) + ". ";
let d = createDetector();
ok(!feed(d, pad + s + s + s), "3 repeats do not fire");
d = createDetector();
ok(feed(d, pad + s + s + s + s)?.h.count === 4, "4 repeats fire");
d = createDetector();
ok(!feed(d, s + s + s + s + "y ".repeat(100)), "4 repeats below the minimum length do not fire");
d = createDetector();
ok(!!feed(d, s + s + s + s + "z ".repeat(1600)), "4 early repeats fire once the block passes the minimum");
d = createDetector();
ok(!feed(d, pad + "Let me check. Let me check. Let me check. Let me check. "), "sentences under 4 words are ignored");
d = createDetector();
ok(!!feed(d, pad + "I SHOULD check the CONFIG file again!\nI should  check the config file again?? i should check the config file again. I should check the config file again. "), "case, spacing and punctuation are normalized");
d = createDetector();
feed(d, pad + s + s + s); d.reset();
ok(!feed(d, s + pad), "reset forgets earlier repeats");
d = createDetector();
ok(!!feed(d, pad + s + s + s + s) && !feed(d, s + s + s + s), "fires once per block");
fx.loops.forEach((b: string, i: number) => {
  const t = trimLoop(b);
  ok(!!t && t.length < b.length && t.startsWith(b.slice(0, 3000)) && /\n\[reasoning trimmed: it repeated ".+" — loop\]$/.test(t), "loop fixture " + i + " must trim to a prefix plus marker");
  ok(t === trimLoop(b), "trimLoop is deterministic " + i);
});
fx.healthy.forEach((b: string, i: number) => ok(trimLoop(b) === null, "healthy fixture " + i + " must not trim"));
ok(trimLoop("short text") === null && trimLoop("") === null, "short text is not trimmed");
process.exit(bad);
EOT
node "$t/t.ts"
echo "OK pi-local thinking loop"
