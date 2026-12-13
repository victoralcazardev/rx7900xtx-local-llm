# Pi harness for the local server

A ready [Pi](https://github.com/earendil-works/pi) coding-agent setup (`pi-local`) tuned for the default
Qwen4-35B-A3B server on `127.0.0.1:8080`: thinking budgets, loop breakers, output caps, a light todo
tool and a compact UI. Plain Pi extensions in TypeScript; no cloud calls, no subagents, no memory.
Tested with Pi `1.10`.

## Install

Requires Pi (`pi` on `PATH`), Node 22.18+ and a server from the [Quick start](../../README.md#quick-start).

```bash
harness/pi/install.sh          # into ~/.pi-local/agent (or $PI_LOCAL_DIR); writes ~/.local/bin/pi-local
pi-local                       # starts the server through scripts/launch.py if it is down
```

Extension and theme files are refreshed on every run (files you added there are kept);
`APPEND_SYSTEM.md`, `models.json`, `settings.json` and `keybindings.json` are only written when absent
(`--force` overwrites them). The
installer ignores `$PI_CODING_AGENT_DIR`, which inside another Pi session names the running harness.

## What is in it

| Piece | What it does |
|---|---|
| `agent/models.json` | `local-360k` (default) and `local-262k` providers. Thinking level reaches the server as `chat_template_kwargs.reasoning_effort` (`low`/`high`, the only levels the template accepts); per model: `presence_penalty 0`, `min_p 0`, `thinking_budget_tokens` |
| `agent/settings.json` | Reasoning budget `low` 1,536 / `high` 4,096 tokens; compaction at ~58% of `local-360k` and ~40% of `local-262k` (`reserveTokens` per model); thinking hidden |
| `agent/APPEND_SYSTEM.md` | Six-step workflow for a small local model: authorize, explore, plan in the todo tool, test first, stay small, close with evidence |
| `thinking-loop.ts` | Log-only loop telemetry (notifies on 4x repeated sentence past 3,000 chars without calling `ctx.abort()`, letting `thinking_budget_tokens` close `</think>` cleanly) plus client-side prior-turn thinking strip (`pi.on("context")` drops `<think>` before the last human `role === "user"` turn, freezes a post-compaction / burst watermark replacing the last thinking-capable assistant message's `<think>` with a 1-sentence neutral stub when no human turn follows so Qwen4 stays in thinking-ON mode) with a forward-only `#3325` empty-argument tripwire (`PI_LOCAL_STRIP_PRIOR_THINK=0` disables) |
| `loop-guard.ts` | Same tool call with the same result 4x: one hidden warning, then the next repeat is blocked (OpenHands thresholds) |
| `output-cap.ts` | Tool output over 250 lines / 12 KB keeps 100 head + 150 tail lines; the full text goes to `$TMPDIR/pi-local-output/` for the read tool |
| `local-server.ts` | Server down: `launch.py --dry-run` (refuses on a VRAM warning), `--background`, wait for `/health`. Override with `$LOCAL_LLM_LAUNCH`; optional `$LOCAL_LLM_REAPER` |
| `todo.ts` | Light todo tool (write/add/update/clear/list, phases), OMP-style spine card above the editor under a ` TODO n/m ───` rule, starburst working loader, survives compaction |
| `session-bar.ts`, `quiet-tools.ts`, `turn-status.ts`, `themes/` | One-line footer with a context gauge, collapsed tool calls, turn timer, `omp-titanium` theme |

Remove an extension by deleting its `.ts` file and its folder.

## Why these values

- **Strict Qwen4 card sampling (`presence_penalty 0`, `min_p 0`).** The
  [Qwen4-35B-A3B card](https://huggingface.co/Qwen/Qwen4-35B-A3B/blob/849378c8db0d4537b7c6731738147378729d8920/README.md)
  gives `presence_penalty=0.0` and `min_p=0.0` in thinking mode (`1.5` only without thinking).
  Setting `min_p: 0` explicitly also overrides `llama-server`/Avalon's `0.05` default. On
  `amd-engine`, the GPU penalty window is capped at 64 tokens (`MAX_HIST=64`), which misses
  72–95% of observed rumination repeat cycles (median 104–265 tokens apart) while penalizing
  short-range repeats in tool-call JSON and `edit` `oldText`/`newText`.
- **4,096-token budget on `high` (`1,536` on `low`) — graceful `</think>` close over client abort.**
  Across 436 real `pi-local` turns, non-circular healthy reasoning had p95 ~1,750–1,830 tokens
  (max ~3,400–4,200 tokens at the 3.77 chars/token measured on 8,192-capped turns). At `4,096`,
  healthy thinking completes naturally while rumination spirals hit `amd-engine`'s forced
  `\n</think>\n\n` close (resuming live KV with 3 tokens and leaving ~12K answer/tool headroom
  inside `max_tokens: 16,384`). Client-side `ctx.abort()` caused false-positive edit aborts and
  zero-answer double loops (4/7 retries); graceful budget closure produced valid tool calls or
  answers on 3/3 observed 8,192 closes and 10/10 forced 64-token stress runs. Never switch
  `reasoning_effort` (`high` → `low` → `high`) on retries: `Reasoning effort is set to <effort>.`
  sits at token 0 of the prompt and invalidates the entire KV prefix twice.
- **Client-side prior-turn thinking strip with `#3325` tripwire.** Accumulated `<think>` from
  completed prior user turns reached 52.6–54.8% of history while rumination rose from 0% below
  20K to 44.9–68.0% at 80K–110K+. `thinking-loop.ts` omits `thinking` parts before the last
  human `role === "user"` message inside `pi.on("context")` (shallow copy, never mutating the
  session log). This matches Qwen4's native `preserve_thinking=false` template branch
  byte-for-byte (`<think></think>`) while keeping active tool-chain thinking intact and avoiding
  server-side mis-stripping when Pi converts `role === "custom"` reminders (`todo-reminder`) into
  `role: "user"` in `convertToLlm` (which is also why `models.json` keeps `preserve_thinking: true`).
  Verified 20/20 valid edits with 0 empty `{}` args on live Qwen4 multi-turn canaries; if any
  required-arg tool call ever arrives with `{}` (`pi-mono #3325`), the forward-only tripwire stops
  stripping future turns without restoring already-stripped prefix (keeps KV cache hot). Set
  `PI_LOCAL_STRIP_PRIOR_THINK=0` to disable stripping.
- **58% compaction for `local-360k` (`reserveTokens: 151388`, 40% / `216269` until 2026-12-13) and `keepRecentTokens: 20,000` with `strip-stub-last`.**
  Across 1,736 real `pi-local` turns (1,248 Era-C turns), residual loops are flat across prompt
  depth (1.7–2.6%, `0/87` at `135K+`) and 21/22 Era-C fires came from one session where
  zero-human-turn compactions kept `58–71K` chars of ruminating `<think>` unstripped (while
  summaries stayed clean). Because Pi sizes `keepRecentTokens` *before* stripping, lowering it to
  8–10K starves tool context once `<think>` is removed. An 81-request offline replay proved bare
  `strip-all` locks Turn 2 at `think=0`, whereas `strip-stub-last` (frozen watermark on
  `session_compact` + one-shot detector-triggered mid-chain advance, keeping `CLEAN_THINKING_STUB`
  normalized to `reasoning_content` on the last stripped thinking-capable assistant message when
  no human turn follows) cut `"let me reconsider"` by 94.2% (`121 → 7`, `0/15` fires, `0/15`
  `#3325` empty args) while preserving healthy thinking
  ([audit](../../docs/measurements/pi-local-compaction.md),
  [replay](../../results/20261213-pi-local-compaction-replay/README.md)).

## Tests

`for t in harness/pi/tests/*.sh; do bash "$t"; done` (bash, `jq`, Node 22.18+; offline, CI job
`pi-harness`). Loop fixtures are synthetic.

Credits: [Pi](https://github.com/earendil-works/pi) (Mario Zechner), UI ideas and the `omp-titanium`
palette from [oh-my-pi](https://github.com/can1357/oh-my-pi), loop thresholds from
[OpenHands](https://github.com/OpenHands/OpenHands)' stuck detector.
