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
| `agent/models.json` | `local-360k` (default) and `local-262k` providers. Thinking level reaches the server as `chat_template_kwargs.reasoning_effort` (`low`/`high`, the only levels the template accepts); per model: `presence_penalty 0`, `min_p 0.05`, `thinking_budget_tokens` |
| `agent/settings.json` | Reasoning budget `low` 2,048 / `high` 8,192 tokens; compaction at ~40% of the window (`reserveTokens` per model); thinking hidden |
| `agent/APPEND_SYSTEM.md` | Six-step workflow for a small local model: authorize, explore, plan in the todo tool, test first, stay small, close with evidence |
| `thinking-loop.ts` | A normalized sentence (>= 4 words) repeated 4x in a reasoning block past 3,000 chars stops the stream; once per user message the model is told to take the safest option or ask one question. Looping blocks are cut out of the history it re-reads |
| `loop-guard.ts` | Same tool call with the same result 4x: one hidden warning, then the next repeat is blocked (OpenHands thresholds) |
| `output-cap.ts` | Tool output over 250 lines / 12 KB keeps 100 head + 150 tail lines; the full text goes to `$TMPDIR/pi-local-output/` for the read tool |
| `local-server.ts` | Server down: `launch.py --dry-run` (refuses on a VRAM warning), `--background`, wait for `/health`. Override with `$LOCAL_LLM_LAUNCH`; optional `$LOCAL_LLM_REAPER` |
| `todo.ts` | Light todo tool (write/add/update/clear/list, phases), card above the editor, survives compaction |
| `session-bar.ts`, `quiet-tools.ts`, `turn-status.ts`, `themes/` | One-line footer with a context gauge, collapsed tool calls, turn timer, `omp-titanium` theme |

Remove an extension by deleting its `.ts` file and its folder.

## Why these values

- **No presence penalty.** The [Qwen4-35B-A3B card](https://huggingface.co/Qwen/Qwen4-35B-A3B/blob/849378c8db0d4537b7c6731738147378729d8920/README.md)
  (2026-12-07) gives `presence_penalty=0.0` in thinking mode (1.5 only without thinking). A penalty
  pushes the second copy of an exact string (edit old/new text, paths, tool JSON) toward another token.
- **8,192-token budget on `high`.** Healthy reasoning in our sessions peaked near 4K tokens (p95);
  longer blocks were loops. `amd-engine` caps the budget at 3/4 of `max_tokens` (16,384).
- **Breaker thresholds.** Replayed over 383 real reasoning blocks: 4 repeats / 3,000 chars fired 37
  times (33 heavy loops, 2 doubtful) vs. 57 (8 doubtful) at 3 / 1,500. The aborted block is not re-sent.
- **Prior reasoning is kept.** Qwen 3.6+ is trained to reuse it (`preserve_thinking`); dropping it
  caused empty-argument tool loops in Pi ([pi-mono #3325](https://github.com/badlogic/pi-mono/issues/3325)),
  so only looping blocks are trimmed.

## Tests

`for t in harness/pi/tests/*.sh; do bash "$t"; done` (bash, `jq`, Node 22.18+; offline, CI job
`pi-harness`). Loop fixtures are synthetic.

Credits: [Pi](https://github.com/earendil-works/pi) (Mario Zechner), UI ideas and the `omp-titanium`
palette from [oh-my-pi](https://github.com/can1357/oh-my-pi), loop thresholds from
[OpenHands](https://github.com/OpenHands/OpenHands)' stuck detector.
