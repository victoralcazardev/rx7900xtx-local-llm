#!/usr/bin/env bash
# pi-local thinking telemetry & prior-turn thinking hygiene (harness/pi/agent/extensions/thinking-loop/core.ts):
# - detector fires once when one normalized sentence (>=4 words) repeats 4x past 3000 chars; silent on healthy blocks.
# - stripPriorThinking drops thinking blocks strictly before the last human `role === "user"` message, keeps
#   active tool-chain thinking and `role === "custom"` boundaries intact, never mutates inputs, and honors
#   forward-only stopAtIndex (tripwire).
# - hasEmptyRequiredToolArgs flags `{}` arguments on required-arg tools (#3325 tripwire).
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cat >"$t/t.ts" <<EOT
import { readFileSync } from "node:fs";
import { createDetector, hasEmptyRequiredToolArgs, stripPriorThinking } from "$repo/harness/pi/agent/extensions/thinking-loop/core.ts";
const fx = JSON.parse(readFileSync("$repo/harness/pi/tests/fixtures/thinking-blocks.json", "utf8"));
let bad = 0;
const ok = (c: boolean, m: string) => { if (!c) { console.error("thinking-loop: " + m); bad = 1; } };
const feed = (d: any, text: string) => {
  for (let i = 0; i < text.length; i += 20) { const h = d.push(text.slice(i, i + 20)); if (h) return { h, at: i + 20 }; }
  return null;
};

// 1. Log-only detector checks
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

// 2. Prior-turn thinking strip (B1): keeps active tool chain & ignores role:"custom" reminders
const msgs = [
  { role: "user", content: "Turn 1" },
  { role: "assistant", content: [{ type: "thinking", thinking: "old thought 1" }, { type: "toolCall", name: "read", arguments: { path: "a.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "file a" }] },
  { role: "assistant", content: [{ type: "thinking", thinking: "old thought 2" }, { type: "text", text: "Done 1" }] },
  { role: "user", content: "Turn 2" },
  { role: "assistant", content: [{ type: "thinking", thinking: "active thought 1" }, { type: "toolCall", name: "read", arguments: { path: "b.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "file b" }] },
  { role: "custom", customType: "todo-reminder", content: "Update todo" },
  { role: "assistant", content: [{ type: "thinking", thinking: "active thought 2" }, { type: "toolCall", name: "edit", arguments: { path: "b.ts", edits: [] } }] },
];
const snap = JSON.stringify(msgs);
const r1 = stripPriorThinking(msgs);
ok(r1.changed === true, "must strip prior user-turn thinking");
ok(JSON.stringify(msgs) === snap, "must never mutate original messages array or objects");
ok((r1.messages[1].content as any[]).length === 1 && (r1.messages[1].content as any[])[0].type === "toolCall", "prior toolCall kept, thinking removed");
ok((r1.messages[3].content as any[]).length === 1 && (r1.messages[3].content as any[])[0].text === "Done 1", "prior text kept, thinking removed");
ok((r1.messages[5].content as any[]).some((p: any) => p.type === "thinking" && p.thinking === "active thought 1"), "active-chain thinking before custom reminder MUST survive");
ok((r1.messages[8].content as any[]).some((p: any) => p.type === "thinking" && p.thinking === "active thought 2"), "active-chain thinking after custom reminder MUST survive");

// Single user turn: no stripping
const single = [{ role: "user", content: "Hi" }, { role: "assistant", content: [{ type: "thinking", thinking: "t" }, { type: "text", text: "ok" }] }];
ok(stripPriorThinking(single).changed === false, "single user turn must not strip");

// Forward-only tripwire: freezing at r1.limit (4, NOT msgs.length=9) keeps Turn 2's active-chain
// thinking (indices 5 and 8) unstripped even after Turn 3 arrives, while older prefix stays stripped.
const msgs3 = [
  ...msgs,
  { role: "user", content: "Turn 3" },
];
ok(r1.limit === 4, "r1.limit must equal lastHumanUser (4), got " + r1.limit);
const rTrip = stripPriorThinking(msgs3, { stopAtIndex: r1.limit });
ok(rTrip.changed === true && rTrip.limit === 4, "older prefix before stopAtIndex remains stripped (KV stable)");
ok(!(rTrip.messages[3].content as any[]).some((p: any) => p.type === "thinking"), "index 3 stays stripped");
ok((rTrip.messages[5].content as any[]).some((p: any) => p.type === "thinking"), "index 5 past stopAtIndex keeps thinking");
ok((rTrip.messages[8].content as any[]).some((p: any) => p.type === "thinking"), "index 8 past stopAtIndex keeps thinking");
// Post-compaction latched tripwire (stopAtIndex: 0) strips nothing
const rPostCompact = stripPriorThinking(msgs3, { stopAtIndex: 0 });
ok(rPostCompact.changed === false && rPostCompact.limit === 0, "stopAtIndex 0 disables stripping after compaction");

// 3. #3325 empty tool-args tripwire checks
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "edit", arguments: {} }] }) === "edit", "flags empty edit args");
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "read", arguments: null }] }) === "read", "flags null read args");
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "edit", arguments: { path: "a.ts" } }] }) === null, "allows non-empty edit args");
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "custom_zero_arg_tool", arguments: {} }] }) === null, "ignores unknown zero-arg tools");
ok(hasEmptyRequiredToolArgs({ role: "user", content: "hi" }) === null, "ignores non-assistant messages");

// Wire check: thinking-loop.ts code must NOT call ctx.abort(), and must wire message_end + session lifecycle
const extCode = readFileSync("$repo/harness/pi/agent/extensions/thinking-loop.ts", "utf8")
  .replace(/\/\/.*$/gm, "");
ok(!extCode.includes("ctx.abort("), "thinking-loop.ts must not call ctx.abort()");
ok(extCode.includes('pi.on("message_end"'), "tripwire must listen on message_end, not message_update");
ok(extCode.includes('pi.on("session_compact"'), "tripwire must latch on session_compact");
ok(extCode.includes('pi.on("session_start"'), "extension state must reset on session_start");
process.exit(bad);
EOT
node "$t/t.ts"
echo "OK pi-local thinking loop"
