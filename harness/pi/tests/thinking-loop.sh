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
import { CLEAN_THINKING_STUB, createDetector, hasEmptyRequiredToolArgs, stripPriorThinking } from "$repo/harness/pi/agent/extensions/thinking-loop/core.ts";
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

// 2b. Post-compaction kept tail (zero human turns) needs a clean stub, not a bare strip
const compacted = [
  { role: "compactionSummary", summary: "earlier work" },
  { role: "assistant", content: [{ type: "thinking", thinking: "old thought", thinkingSignature: "reasoning_content" }, { type: "toolCall", name: "read", arguments: { path: "a.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "file a" }] },
  { role: "assistant", content: [{ type: "thinking", thinking: "tail thought", thinkingSignature: "reasoning_content" }, { type: "toolCall", name: "read", arguments: { path: "b.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "file b" }] },
];
const compactedSnap = JSON.stringify(compacted);
const c1 = stripPriorThinking(compacted, { minLimit: 5 });
ok(c1.changed === true && c1.limit === 5, "post-compaction tail must strip, got limit " + c1.limit);
ok(JSON.stringify(compacted) === compactedSnap, "post-compaction strip must never mutate the input");
ok((c1.messages[1].content as any[]).length === 1 && (c1.messages[1].content as any[])[0].type === "toolCall", "post-compaction: asst1 thinking stripped, toolCall kept");
ok((c1.messages[2].content as any[])[0].text === "file a", "post-compaction: toolResult 1 preserved");
const stubPart = (c1.messages[3].content as any[])[0];
ok(stubPart.type === "thinking" && stubPart.thinking === CLEAN_THINKING_STUB, "post-compaction: asst2 thinking replaced with CLEAN_THINKING_STUB");
ok(stubPart.thinkingSignature === "reasoning_content", "post-compaction: asst2 thinkingSignature preserved");
ok((c1.messages[3].content as any[])[1].type === "toolCall", "post-compaction: asst2 toolCall kept after stub");
ok((c1.messages[4].content as any[])[0].text === "file b", "post-compaction: toolResult 2 preserved");
const c1Again = stripPriorThinking(c1.messages, { minLimit: 5 });
ok(c1Again.changed === false, "post-compaction strip must be idempotent");

// Turn-2 KV prefix stability: frozen watermark keeps the compacted prefix byte-identical
const msgs4 = [
  ...c1.messages,
  { role: "assistant", content: [{ type: "thinking", thinking: "healthy thought", thinkingSignature: "reasoning_content" }, { type: "toolCall", name: "edit", arguments: { path: "b.ts", edits: [] } }] },
  { role: "toolResult", content: [{ type: "text", text: "file c" }] },
];
const c2 = stripPriorThinking(msgs4, { minLimit: 5 });
ok(JSON.stringify(c2.messages.slice(0, 5)) === JSON.stringify(c1.messages), "frozen watermark must keep the first 5 messages byte-identical");
ok((c2.messages[5].content as any[]).some((p: any) => p.type === "thinking" && p.thinking === "healthy thought"), "asst3 past the watermark keeps its real thinking");

// Compaction followed by a human turn: both assistant messages stripped without a stub
const compactedUser = [
  ...compacted,
  { role: "user", content: "next" },
];
const c3 = stripPriorThinking(compactedUser, { minLimit: 6 });
ok(c3.changed === true && c3.limit === 6, "human turn after compaction must strip up to the watermark");
ok(!(c3.messages[1].content as any[]).some((p: any) => p.type === "thinking"), "human-after-compaction: asst1 stripped");
ok(!(c3.messages[3].content as any[]).some((p: any) => p.type === "thinking"), "human-after-compaction: asst2 stripped with no stub");

// Fresh-session mid-chain burst (lastHumanUser === 0) stubs the tail assistant message
const burst = [
  { role: "user", content: "start" },
  { role: "assistant", content: [{ type: "thinking", thinking: "burst thought 1" }, { type: "toolCall", name: "read", arguments: { path: "a.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "file a" }] },
  { role: "assistant", content: [{ type: "thinking", thinking: "burst thought 2" }, { type: "toolCall", name: "read", arguments: { path: "b.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "file b" }] },
];
const b1 = stripPriorThinking(burst, { minLimit: 5 });
ok(b1.changed === true && b1.limit === 5, "burst fixture must strip up to the watermark");
ok(!(b1.messages[1].content as any[]).some((p: any) => p.type === "thinking"), "burst: asst1 stripped");
const burstStub = (b1.messages[3].content as any[])[0];
ok(burstStub.type === "thinking" && burstStub.thinking === CLEAN_THINKING_STUB, "burst: asst2 thinking replaced with CLEAN_THINKING_STUB");
ok(burstStub.thinkingSignature === "reasoning_content", "burst: asst2 stub gets the default thinkingSignature");

// Non-thinking / already-clean history: no change and no synthetic stub
const clean = [
  { role: "compactionSummary", summary: "earlier work" },
  { role: "assistant", content: [{ type: "text", text: "one" }] },
  { role: "toolResult", content: [{ type: "text", text: "file a" }] },
  { role: "assistant", content: [{ type: "toolCall", name: "read", arguments: { path: "b.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "file b" }] },
];
const cleanSnap = JSON.stringify(clean);
const cClean = stripPriorThinking(clean, { minLimit: 5 });
ok(cClean.changed === false && cClean.limit === 5, "clean history must not change");
ok(JSON.stringify(cClean.messages) === cleanSnap, "clean history must not gain a stub");

// Tripwire interactions with the watermark
const cStop0 = stripPriorThinking(compacted, { minLimit: 5, stopAtIndex: 0 });
ok(cStop0.changed === false && cStop0.limit === 0 && cStop0.stubIndex === null, "stopAtIndex 0 must override minLimit");
const cStop5 = stripPriorThinking(compacted, { minLimit: 10, stopAtIndex: 5 });
ok(cStop5.limit === 5, "stopAtIndex 5 must clamp minLimit 10 to 5, got " + cStop5.limit);

// Codex P2 #1: Signature normalization — empty, null, unknown, and structured reasoning_details signatures normalize to reasoning_content
const sigCases: Array<[string, any, string]> = [
  ["empty signature", { type: "thinking", thinking: "old", thinkingSignature: "", extra: 1 }, "reasoning_content"],
  ["null signature", { type: "thinking", thinking: "old", thinkingSignature: null }, "reasoning_content"],
  ["unknown signature", { type: "thinking", thinking: "old", thinkingSignature: "opaque_blob" }, "reasoning_content"],
  ["details signature", { type: "thinking", thinking: "old", thinkingSignature: JSON.stringify([{ type: "reasoning.text", text: "secret original" }]) }, "reasoning_content"],
  ["valid reasoning field", { type: "thinking", thinking: "old", thinkingSignature: "reasoning" }, "reasoning"],
];
for (const [label, part, wantSig] of sigCases) {
  const m = [
    { role: "compactionSummary", summary: "s" },
    { role: "assistant", content: [part, { type: "toolCall", name: "bash", arguments: { command: "ls" } }] },
    { role: "toolResult", content: [{ type: "text", text: "ok" }] },
  ];
  const r = stripPriorThinking(m, { minLimit: 3 });
  const stub = (r.messages[1].content as any[])[0];
  ok(r.changed === true && stub.thinking === CLEAN_THINKING_STUB && stub.thinkingSignature === wantSig, label + ": normalized signature=" + stub.thinkingSignature);
  ok(Object.keys(stub).length === 3, label + ": must drop extra properties from stub");
  ok(stripPriorThinking(r.messages, { minLimit: 3 }).changed === false, label + ": normalized output must be idempotent");
}
// Unnormalized stub text match with null signature must still normalize
const unnormStub = [
  { role: "compactionSummary", summary: "s" },
  { role: "assistant", content: [{ type: "thinking", thinking: CLEAN_THINKING_STUB, thinkingSignature: null }, { type: "toolCall", name: "bash", arguments: { command: "ls" } }] },
  { role: "toolResult", content: [{ type: "text", text: "ok" }] },
];
ok(stripPriorThinking(unnormStub, { minLimit: 3 }).changed === true, "null signature with matching stub text must still normalize");

// Codex P2 #2: Tripwire freezes the rendered prefix (including stub placement) even after a later human turn arrives
const frozenPrefix = stripPriorThinking(compacted, { minLimit: 5 });
ok(frozenPrefix.stubIndex === 3, "compacted stubIndex must be 3");
const afterHuman = [...compacted, { role: "user", content: "follow up" }];
const frozenNext = stripPriorThinking(afterHuman, {
  minLimit: 5,
  stopAtIndex: frozenPrefix.limit,
  frozenStubIndex: frozenPrefix.stubIndex,
});
ok(JSON.stringify(frozenNext.messages.slice(0, 5)) === JSON.stringify(frozenPrefix.messages), "tripwire must keep rendered stub prefix byte-identical after human turn");

// Codex P2 #3: Mixed-model history ending in a non-thinking assistant must NOT inject synthetic thinking
const mixedModel = [
  { role: "compactionSummary", summary: "older work" },
  { role: "assistant", content: [{ type: "thinking", thinking: "old model thinking" }, { type: "toolCall", name: "read", arguments: { path: "a.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "a" }] },
  { role: "assistant", content: [{ type: "toolCall", name: "read", arguments: { path: "b.ts" } }] },
  { role: "toolResult", content: [{ type: "text", text: "b" }] },
];
const mixedRes = stripPriorThinking(mixedModel, { minLimit: 5 });
ok(mixedRes.changed === true && mixedRes.stubIndex === null, "mixed-model tail must not get stubIndex");
ok(!(mixedRes.messages[1].content as any[]).some((p: any) => p.type === "thinking"), "mixed-model: older thinking stripped");
ok(!(mixedRes.messages[3].content as any[]).some((p: any) => p.type === "thinking"), "mixed-model: non-thinking tail stays without synthetic thinking");

// 3. #3325 empty tool-args tripwire checks
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "edit", arguments: {} }] }) === "edit", "flags empty edit args");
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "read", arguments: null }] }) === "read", "flags null read args");
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "edit", arguments: { path: "a.ts" } }] }) === null, "allows non-empty edit args");
ok(hasEmptyRequiredToolArgs({ role: "assistant", content: [{ type: "toolCall", name: "custom_zero_arg_tool", arguments: {} }] }) === null, "ignores unknown zero-arg tools");
ok(hasEmptyRequiredToolArgs({ role: "user", content: "hi" }) === null, "ignores non-assistant messages");

// 4. Behavioral lifecycle test of thinking-loop.ts (mock ExtensionAPI)
const extModule = await import("$repo/harness/pi/agent/extensions/thinking-loop.ts");
const handlers = new Map<string, (e: any, ctx: any) => any>();
const notifications: string[] = [];
const mockApi: any = { on: (ev: string, fn: (e: any, ctx: any) => any) => handlers.set(ev, fn) };
const mockCtx: any = { hasUI: true, ui: { notify: (msg: string) => notifications.push(msg) } };
extModule.default(mockApi);

handlers.get("session_start")?.({}, mockCtx);
handlers.get("session_compact")?.({}, mockCtx);
const lc1 = handlers.get("context")?.({ messages: compacted }, mockCtx);
ok(!!lc1 && (lc1.messages[3].content as any[])[0].thinking === CLEAN_THINKING_STUB, "lifecycle: post-compact context applies stub");
const lc2 = handlers.get("context")?.({ messages: [...compacted, { role: "assistant", content: [{ type: "thinking", thinking: "t2" }, { type: "toolCall", name: "bash", arguments: { command: "ls" } }] }] }, mockCtx);
ok(!!lc2 && JSON.stringify(lc2.messages.slice(0, 5)) === JSON.stringify(lc1.messages), "lifecycle: turn 2 freezes watermark & prefix");
handlers.get("message_end")?.({ message: { role: "assistant", content: [{ type: "toolCall", name: "edit", arguments: {} }] } }, mockCtx);
const lcFrozen = handlers.get("context")?.({ messages: [...compacted, { role: "user", content: "hi" }] }, mockCtx);
ok(!!lcFrozen && JSON.stringify(lcFrozen.messages.slice(0, 5)) === JSON.stringify(lc1.messages), "lifecycle: #3325 tripwire freezes stub prefix across later human turn");

// Reset and verify detector hit triggers mid-chain burst watermark on next context
handlers.get("session_start")?.({}, mockCtx);
handlers.get("message_update")?.({ assistantMessageEvent: { type: "thinking_start" } }, mockCtx);
const loopSentence = "Actually let me reconsider this entire approach right now. ";
handlers.get("message_update")?.({ assistantMessageEvent: { type: "thinking_delta", delta: pad + loopSentence.repeat(4) } }, mockCtx);
ok(notifications.some((n) => n.includes("scheduling clean-stub strip")), "lifecycle: detector hit notifies and arms burst latch");
const burstCtx = handlers.get("context")?.({ messages: burst }, mockCtx);
ok(!!burstCtx && (burstCtx.messages[3].content as any[])[0].thinking === CLEAN_THINKING_STUB, "lifecycle: burst latch strips active chain with stub");

// Wire check: thinking-loop.ts code must NOT call ctx.abort()
const extCode = readFileSync("$repo/harness/pi/agent/extensions/thinking-loop.ts", "utf8")
  .replace(/\/\/.*$/gm, "");
ok(!extCode.includes("ctx.abort("), "thinking-loop.ts must not call ctx.abort()");
process.exit(bad);
EOT
node "$t/t.ts"
echo "OK pi-local thinking loop"
