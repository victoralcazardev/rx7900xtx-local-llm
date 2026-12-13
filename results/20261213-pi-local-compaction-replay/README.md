# Offline compaction-strip replay on `amd-engine` (`qwen4-sc117-amd` / `360k`)

Controlled **81-request** offline replay (`45` Phase-1 trials + `36` Phase-2 stub/Turn-2 probes)
testing whether stripping kept `<think>` (`reasoning_content`) blocks at Pi compaction boundaries
eliminates `"Actually, let me reconsider."` rumination carryover without triggering `pi-mono #3325`
empty-argument (`{}`) tool calls or locking Qwen4 into `thinking=OFF`. Measured on 2026-12-13 for
[`pi-local-compaction.md`](../../docs/measurements/pi-local-compaction.md).

## Setup and commands

- **Model & engine:** `qwen4-sc117-amd` / `360k` (`SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF`
  `IQ3_XXS` MTP 2026-12-07 + ISTA `ngram-Q8_0` + RAM-protected `mmproj-BF16`), `amd-engine`
  (`Maggus407` `6982072` + 17 `jaro` SC117 patches + untiered KV guard + `draft_vocab_es_q4x.u32`),
  RX 7900 XTX at 272 W (`--ctx 360448 --kv q8 --spec 3 --margins 0.5,1,2 --suffix hybrid:12
  --prefill f16 --preload --prefix-cache-mb 6144 --vision-reserve 2560`, `AMD_ENGINE_PLE_POPULATE=0`).
- **Slices replayed:** three real post-compaction contexts (`L734`, `L786`, `L857`) extracted from
  the `2026-12-12` burst session (`compactionSummary` rendered as Pi `1.10.0` `role: "user"` +
  kept `(assistant, toolResult)` pairs capped by `output-cap.ts`, omitting partial trailing `L785`
  on `L786`).
- **Sampling (`harness/pi/agent/models.json` + `settings.json`):** `temperature 1.0`, `top_k 20`,
  `min_p 0.0`, `presence_penalty 0.0`, `max_tokens 16384`, `thinking_budget_tokens 4096`,
  `chat_template_kwargs: {"enable_thinking": true, "preserve_thinking": true,
  "reasoning_effort": "high"}`, `seed = 101..105` (5 replicates per `(slice, arm)`).
- **Detectors:** `thinking-loop/core.ts` (`REPEATS=4`, `MIN_CHARS=3000`, `MIN_WORDS=4`) and
  `hasEmptyRequiredToolArgs` (`REQUIRED_ARG_TOOLS`).
- **Commands** (git-ignored scratch runner keeping private session text local):
  - Phase 1: `python3 _tmp/replay_compaction_strip.py --reps 5 --out _tmp/replay_compaction_results.json`
  - Phase 2: `python3 _tmp/replay_compaction_strip.py --arms strip-stub-last,strip-clean-head-last --reps 5 --turn2-check --out _tmp/replay_stub_probe.json`

## Summary by arm (`n = 15` trials per arm)

| Arm | Loop detector fires | `let me reconsider` total (mean / max) | Mean / median `<think>` chars | `think > 0` turns | Empty `{}` tool args (`#3325`) | Valid `tool_calls` | Mean wall (s) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `unstripped` (baseline) | 3 / 15 | 121 (8.07 / 17) | 5,630.8 / 5,573 | 15 / 15 | 0 / 15 | 15 / 15 | 9.62 |
| `keep-last-1` (last kept `<think>` kept) | 1 / 15 | 83 (5.53 / 20) | 3,360.5 / 2,631 | 11 / 15 | 0 / 15 | 15 / 15 | 5.49 |
| `strip-all` (all kept `<think>` removed) | 0 / 15 | 0 (0.00 / 0) | **0.0 / 0** (T2 locked 0) | **0 / 15** | 0 / 15 | 15 / 15 | 2.10 |
| `strip-clean-head-last` (<=300 ch pre-reconsider) | 0 / 15 | 28 (1.87 / 7) | 3,487.5 / 3,268 | 13 / 15 | 0 / 15 | 15 / 15 | 6.02 |
| **`strip-stub-last` (1-sentence neutral stub)** | **0 / 15** | **7 (0.47 / 6)** | **1,522.7 / 716** | **10 / 15** | **0 / 15** | **15 / 15** | **3.91** |

## `strip-all` Turn-1 -> Turn-2 probe (`n = 3`)

Appending Turn-1's returned `tool_calls` (with `think=0`) plus a synthetic `exit 0` `role: "tool"`
result (`seed=201`) proved that bare `strip-all` keeps Qwen4 locked in `think=0` on Turn 2:

| Slice | Turn-1 `<think>` chars (wall) | Turn-2 prompt tokens | Turn-2 output tokens | Turn-2 `<think>` chars | Turn-2 `tool_calls` (`empty`) | Turn-2 wall (s) |
|---|---:|---:|---:|---:|---|---:|
| `L734` | 0 (3.46 s) | 19,779 | 331 | **0** | `['bash']` (`[]`) | 1.03 |
| `L786` | 0 (1.96 s) | 17,209 | 99 | **0** | `['bash']` (`[]`) | 0.34 |
| `L857` | 0 (2.73 s) | 19,941 | 97 | **0** | `['bash']` (`[]`) | 0.36 |

## Breakdown by slice and arm (`n = 5` replicates per cell)

| Slice · Arm | Prompt tokens | Loop fires | `reconsider` total (mean / max) | Mean / median `<think>` chars (`min..max`) | Empty `{}` args | Mean wall (s) |
|---|---:|---:|---:|---|---:|---:|
| `L734` · `unstripped` | 37,754 | 0 / 5 | 50 (10.0 / 14) | 5,186.8 / 5,573 (`3,384..5,929`) | 0 | 8.31 |
| `L734` · `keep-last-1` | 19,926 | 0 / 5 | 34 (6.8 / 12) | 3,531.6 / 3,095 (`2,287..6,240`) | 0 | 4.98 |
| `L734` · `strip-all` | 18,778 | 0 / 5 | 0 (0.0 / 0) | 0.0 / 0 (`0..0`) | 0 | 2.51 |
| `L734` · `strip-clean-head-last` | 18,872 | 0 / 5 | 11 (2.2 / 5) | 3,138.6 / 3,268 (`1,451..4,839`) | 0 | 4.86 |
| **`L734` · `strip-stub-last`** | **18,794** | **0 / 5** | **0 (0.0 / 0)** | **939.4 / 1,125 (`0..1,596`)** | **0** | **3.13** |
| `L786` · `unstripped` | 37,358 | 3 / 5 | 49 (9.8 / 17) | 8,010.6 / 7,856 (`6,275..10,149`) | 0 | 12.64 |
| `L786` · `keep-last-1` | 20,677 | 1 / 5 | 20 (4.0 / 20) | 2,403.0 / 0 (`0..12,015`) | 0 | 4.20 |
| `L786` · `strip-all` | 16,581 | 0 / 5 | 0 (0.0 / 0) | 0.0 / 0 (`0..0`) | 0 | 1.48 |
| `L786` · `strip-clean-head-last` | 16,721 | 0 / 5 | 6 (1.2 / 3) | 2,029.4 / 112 (`0..5,034`) | 0 | 3.66 |
| **`L786` · `strip-stub-last`** | **16,597** | **0 / 5** | **0 (0.0 / 0)** | **70.0 / 0 (`0..350`)** | **0** | **1.78** |
| `L857` · `unstripped` | 38,314 | 0 / 5 | 22 (4.4 / 7) | 3,695.0 / 3,285 (`2,473..4,962`) | 0 | 7.91 |
| `L857` · `keep-last-1` | 21,515 | 0 / 5 | 29 (5.8 / 8) | 4,147.0 / 5,030 (`1,853..6,007`) | 0 | 7.29 |
| `L857` · `strip-all` | 19,102 | 0 / 5 | 0 (0.0 / 0) | 0.0 / 0 (`0..0`) | 0 | 2.31 |
| `L857` · `strip-clean-head-last` | 19,128 | 0 / 5 | 11 (2.2 / 7) | 5,294.4 / 6,173 (`1,562..8,911`) | 0 | 9.53 |
| **`L857` · `strip-stub-last`** | **19,118** | **0 / 5** | **7 (1.4 / 6)** | **3,558.6 / 1,309 (`553..10,314`)** | **0** | **6.82** |

## Conclusion

- **`strip-stub-last` adopted in `harness/pi/`:** `keep-last-1` failed to stop carryover (`83`
  repeats, `1/15` fires at `20×`, and `29` vs. `22` on `L857`), while bare `strip-all` locked `3/3`
  Turn-2 probes into `think=0` because `amd-engine` renders stripped assistant turns as
  `<think></think>`. Replacing only the last thinking-capable stripped assistant message's `<think>`
  with a neutral 1-sentence stub (`CLEAN_THINKING_STUB`, normalized to `thinkingSignature:
  "reasoning_content"` / supported plain reasoning field) when no human `role === "user"` turn
  follows it eliminates loop fires (`0/15`), cuts `"let me reconsider"` by **94.2%** (`121 → 7`, `0`
  on `L734` and `L786`), produces **`0/15` `#3325` empty `{}` args**, restores healthy thinking
  (`10/15 > 0`, mean `1,522.7` chars), and cuts mean turn wall time by **2.5×** (`9.62 → 3.91 s`).
