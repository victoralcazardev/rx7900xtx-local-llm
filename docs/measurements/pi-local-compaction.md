# `pi-local` compaction, thinking loops, and `360k` vs. `400k+` ceiling

Empirical audit of `qwen4-sc117-amd` / `360k` real-session VRAM logs, **1,736** real `pi-local`
assistant turns (`29` sessions, `17` compactions), and Pi `1.10.0` vs. OMP `19.5.1` compaction
mechanics (2026-12-13), reviewed by a four-model, three-family senior panel. For the earlier
October 2026 `27B` / `262k` traffic study, see [`agent-traffic.md`](agent-traffic.md).

## Current conclusion (2026-12-13)

- **Keep `qwen4-sc117-amd` / `360k` as default; do not promote `400k+` or `450k` as default:**
  `360k` leaves `2,585 MiB` free VRAM in clean benchmarks, but real desktop coding sessions peaked at
  `23,416 MiB` (`1,143 MiB` free) and one 4-hour session terminated in `VK_ERROR_DEVICE_LOST`. Each
  +48Ki tokens costs `+594 MiB` of `q8` KV, pushing `400k+` or `450k` with vision below safe desktop
  margin.
- **`pi-local` compacts `local-360k` at 58% (`209,060` tokens, `reserveTokens: 151388`) since
  2026-12-13** (was 40%, `144,179`): `360k` untiered copy-parks up to 223K, so sub-agent returns
  stay under 0.5 s below the trigger ([`20261213-qwen4-amd-engine-512k-tiered`](../../results/20261213-qwen4-amd-engine-512k-tiered/README.md)).
  Keep `keepRecentTokens: 20000`; do not drop the threshold to 35% (`126,157` tokens). Loop rate
  between 145K and 209K is not yet measured in real sessions.
- **Residual thinking loops are flat across prompt depth, not depth-driven:** across `1,248` Era-C
  turns (`4,096` thinking cap + log-only detector + prior-human-turn `<think>` strip), thinking-loop
  rate dropped from 9.5%/12.4% to **1.8% (`22/1,248`)**, with **0/1,912 tool-call loops**
  (`loop-guard.ts` never triggered). Era-C loop rate by depth is `40–60K` 2.0%, `60–80K` 1.7%,
  `80–100K` 2.4%, `100–120K` 2.6%, `120–135K` 1.8%, and **`135K+` 0/87 (0.0%)**; **21 of 22**
  fires came from one session, while 3 other Era-C sessions had **0 fires**.
- **Root cause verified in raw session JSONL (`<think>` carryover across zero-human-turn
  compactions):** `stripPriorThinking`
  ([`core.ts`](../../harness/pi/agent/extensions/thinking-loop/core.ts#L49-L73)) strips `<think>`
  only before the last `role === "user"` message. At compaction (where Pi emits
  `role: "compactionSummary"` and kept tails in autonomous chains have `human_users=0`),
  `lastHumanUser <= 0` causes an early return with `changed: false`. All 5 compaction summaries in
  the burst session were clean (`0` `"reconsider"` / `"actually"`), while `keepRecentTokens: 20000`
  carried **58,041–70,742 chars** of ruminating `<think>` (**26–107× `"let me reconsider"`**, up
  to ~88% of the kept tail) straight into the next epoch.
- **Lowering `keepRecentTokens` without stripping fails, and lowering it with stripping starves
  tool context:** Pi sizes the tail *before* `pi.on("context")` strips `<think>`. Once `<think>` is
  stripped cleanly at compaction, `keepRecentTokens: 20000` shrinks naturally to ~2.4K–6K of real
  tool results; cutting the budget to 8K–10K leaves almost no working tail.
- **Compaction carryover acts as a ratchet, while zero-human chains can also escalate inside an
  epoch:** the clean 626-turn Era-C control session carried healthy `<think>` across 3 compactions
  (`0/3/0` `"reconsider"`) with 0 fires, whereas in the burst session a human turn (`L788`) reset
  repeats to `0` and they climbed back to `12` over ~100 zero-human entries before the next
  compaction.
- **OMP `19.5.1` does not perform automatic new-session handoff:** `methodOrder: [shake, handoff]`
  compacts **in-place** in the same session (`handoffSaveToDisk: true` saves a recovery file);
  `/new` is manual, and experimental `new_context` is off by default. OMP's `local-262k` history
  (`744` turns, max `211,471` tokens, 0 compactions) shows the same **1.5%** residual thinking-loop
  rate.
- **Pi `1.10.0` auto-handoff feasibility:** `ctx.newSession()` is restricted to
  `ExtensionCommandContext` (absent from event handlers to prevent deadlocks); autonomous handoff
  is feasible via `agent_settled` → `pi.sendUserMessage("/auto-handoff", { expandPromptTemplates: true })`
  plus `todo.ts` migration, but deferred as fallback.
- **Offline replay + landed `thinking-loop` fix (`strip-stub-last`):** an 81-request offline replay
  ([results](../../results/20261213-pi-local-compaction-replay/README.md)) proved `keep-last-1`
  still leaks rumination (`83` repeats, `1/15` fires) and bare `strip-all` locks `3/3` Turn-2
  probes at `think=0` via `<think></think>` imitation, whereas **`strip-stub-last`** cuts repeats
  **94.2%** (`121 → 7`, `0/15` fires, `0/15` `#3325` `{}` args) while restoring thinking (`mean
  1,522.7` chars, `3.91 s` vs. `9.62 s`). Implemented in [`harness/pi/`](../../harness/pi/README.md)
  with a frozen compaction watermark, detector-triggered mid-chain advance, normalized
  `reasoning_content` stub metadata, mixed-model tail guard, and frozen `#3325` tripwire stub
  placement.

## 1. Real-session VRAM ceiling (`360k` vs. `400k+`)

### Exact `amd-engine` KV scaling

In `amd-engine`, Qwen4-35B-A3B allocates **11** `AttnCache` instances (10 trunk full-attention
layers + 1 embedded MTP layer; 30 Gated-DeltaNet layers stay fixed at **62.8 MiB**, `65.9 MB`).
Per-token `q8` KV cost (`544 B` K + `544 B` V + `64 B` pooled f16 indexer per cache) is
`1,152 B/tok/cache`, totaling **12,672 B/token (`12.375 KiB/token`)** across all 11 caches (`23,232 B/token` in `f16`), plus `22,528 B` fixed raw-key ring overhead. Each +48Ki tokens adds
**+594 MiB** of KV VRAM:

| Context | `q8` KV + MTP | Card-wide VRAM used | Free VRAM (24 GiB) | Source / status |
|---|---:|---:|---:|---|
| `262,144` (`262k`) | 3.09 GiB | 20,658 MiB | 3,902 MiB | Measured benchmark (`pop0`, GPU vision; [results](../../results/20261212-qwen4-amd-engine-vulkan/README.md)) |
| `360,448` (`360k`) | 4.25 GiB | **21,975 MiB** | **2,585 MiB** | **Measured default** (`--vision-reserve 2560`, 300/850 MiB GPU vision) |
| `409,600` (`400k`) | 4.83 GiB | 22,242 MiB | 2,318 MiB | Measured **text-only** (no vision); ~1,991 MiB free est. with vision |
| `450,560` (`450k`) | 5.32 GiB | ~23,057 MiB | ~1,503 MiB | Estimate with vision (`jaro` headline is text-only) |
| `524,288` (`512k`) | 6.19 GiB | ~23,955 MiB | ~605 MiB | Estimate (`--ctx` ceiling; breaks desktop margin) |

Upstream `Maggus407/AMD-XTX-Qwen4-Engine` (`33151a4`) still hard-caps `--ctx` at `262,144` (trading
capacity for `--seqs 2` and `--park`). Contexts `400k–524k` exist only via `jarojarojaro-jaro/7900-xtx`
patch `0002` + [`amd-engine-6982072-sc117-untiered.patch`](../../engine-patches/amd-engine-6982072-sc117-untiered.patch).
Qwen4-35B-A3B has a `1,048,576` native window (no YaRN/RoPE scaling); `360,448` is purely a
VRAM-fit boundary.

### Real desktop telemetry (`2026-12-12`)

Clean benchmark peaks overstate real desktop headroom (`--prefix-cache-mb 6144` shares VRAM L1 +
host L2; compositor and background apps consume card memory):

| Session log (`360k`) | Samples | Peak VRAM used | Min free VRAM | Samples `< 2,048 MiB` | Samples `< 1,536 MiB` | Outcome |
|---|---:|---:|---:|---:|---:|---|
| `200414` (5 h 9 min) | 3,705 | **23,416 MiB** | **1,143 MiB** | 1,603 | 84 | Completed; frequent sub-2 GiB margin |
| `153601` (~4 h) | 2,998 | 22,844 MiB | 1,715 MiB | 16 | 0 | `amdgpu` `ring comp_1.0.1 timeout` → `VK_ERROR_DEVICE_LOST` (not OOM; 0 `-ENOMEM`) |
| `194656` | 206 | 23,039 MiB | 1,520 MiB | 72 | 3 | Short run; already near 1.5 GiB |

`journalctl -k` at `19:38:59` confirms the `153601` reset was `ring comp_1.0.1 timeout` on
`amd-engine-serv` (`Ring comp_1.0.1 reset succeeded`, `device wedged, but no recovery needed`) with
`1,715 MiB` free VRAM — the same `PF_MAX_TOK=2048` compute-ring watchdog class noted in
[`DECISIONS.md`](../DECISIONS.md) (2026-12-12 Pi anti-loop row).

### The percentage trap

Raising `--ctx` while dropping the compaction percentage does not compact earlier: `409,600 × 35% = 143,360` tokens vs. `360,448 × 40% = 144,179` tokens (virtually identical), and `450,560 × 35% = 157,696` tokens (deeper than `360k` at `40%`). Compaction triggers must be reasoned about in absolute tokens.

## 2. Empirical `pi-local` loop and compaction audit (1,736 turns)

Dataset: all **29** JSONL session files in `~/.pi-local/agent/sessions/` (`2026-12-12 15:36:57Z` to
`2026-12-13 01:12:40Z`), **1,736** assistant turns, **1,912** tool calls (`bash` 1,400, `edit` 179,
`read` 157, `todo` 128, `write` 48), **17** compactions, 100% on `local-360k` with `thinkingLevel: high`,
98% with `cacheRead > 0`. Prompt depth (`input + cacheRead`): p50 `78,513`, p75 `106,043`, p90 `128,156`,
p95 `137,644`, max `144,923`. Exact detector rules match [`thinking-loop/core.ts`](../../harness/pi/agent/extensions/thinking-loop/core.ts#L11-L43) (sentence ≥ 4 words repeated ≥ 4× past `3,000` chars) and [`loop-guard/core.ts`](../../harness/pi/agent/extensions/loop-guard/core.ts).

| Era | Config (`harness/pi/`) | Turns | Loop fires | Rate | p90 think chars | Max think chars | Aborted / `length` / `error` |
|---|---|---:|---:|---:|---:|---:|---|
| A | Uncapped, no strip (`0ea55de` prior) | 391 | 37 | 9.5% | 12,074 | 56,164 (~14K tok) | 1 / 0 / 0 |
| B | `8,192` cap + `ctx.abort()` (`baecfb6`) | 97 | 12 | 12.4% | 14,665 | 32,016 (8,192 cap) | 11 / 0 / 0 |
| **C** | **`4,096` cap + log-only + `stripPriorThinking` (`75466ed`)** | **1,248** | **22** | **1.8%** | **6,131** | **16,458 (4,096 cap)** | **2 / 0 / 0** |

Era-C thinking-loop rate by prompt depth (`input + cacheRead`, `n = 1,248`):

| Depth bucket | Turns | Fires | Rate |
|---|---:|---:|---:|
| `0–20K` | 20 | 0 | 0.0% |
| `20–40K` | 91 | 0 | 0.0% |
| `40–60K` | 256 | 5 | 2.0% |
| `60–80K` | 241 | 4 | 1.7% |
| `80–100K` | 250 | 6 | 2.4% |
| `100–120K` | 190 | 5 | 2.6% |
| `120–135K` | 113 | 2 | 1.8% |
| `135K+` | 87 | **0** | **0.0%** |

Tool-call loops across all `1,912` calls: **0** `same` (×4), **0** `error` (×3), **0** `pingpong`
(×6); maximum consecutive identical call run was `2`. `loop-guard.ts` never had to intervene; the
only failure mode observed in practice is thinking rumination on `"Actually, let me reconsider."`.

## 3. Root cause: `<think>` carryover across zero-human-turn compactions

Comparing the sole Era-C burst session (`23-23-04`, `440` turns, `21` of `22` Era-C fires) against
the clean `626`-turn Era-C control session (`20-28-02`, `0` fires):

| Session · compaction line | `tokensBefore` | Summary chars | `"reconsider"` / `"actually"` in summary | Kept human users | Kept asst msgs | Kept `<think>` chars | Kept `"let me reconsider"` | Immediate post-compact effect |
|---|---:|---:|---|---:|---:|---:|---:|---|
| `23-23-04` `L293` (#1) | 144,259 | 12,655 | 0 / 0 | 0 | 28 | 36,862 | 11 | Contagion builds inside epoch |
| `23-23-04` `L526` (#2) | 144,542 | 21,925 | 0 / 0 | 0 | 22 | 38,375 | 27 | Builds toward `#3` |
| `23-23-04` `L734` (#3) | 144,430 | 21,757 | 0 / 0 | 0 | 8 | **58,041** | **26** | Next turn `L735` (`43.5K`) hits **14×**, `L738` **28×**, `L777` **29×** |
| `23-23-04` `L786` (#4) | 129,891 | 25,177 | 0 / 0 | 0 | 7 | **70,742** | **107** | Human msg at `L788` triggers strip → `L793..L800` drop to `4, 3, 4, 0`; climbs back to `12` across ~100 zero-human turns |
| `23-23-04` `L857` (#5) | 147,400 | 25,263 | 0 / 0 | 0 | 8 | **66,678** | **61** | `L858` hits **11×**, `L861` **9×**; human msg `L890` drops `L909`/`L972`/`L974` to `1, 1, 1` |
| `20-28-02` `L252` (ctrl #1) | 145,327 | 17,949 | 0 / 2 | 0 | 31 | 25,115 | 0 | 0 fires |
| `20-28-02` `L672` (ctrl #2) | 145,197 | 15,983 | 0 / 0 | 1 | 45 | 29,938 | 3 | 0 fires |
| `20-28-02` `L1319` (ctrl #3) | 145,657 | 11,234 | 0 / 0 | 0 | 38 | 53,490 | 0 | 0 fires |

Also note two Pi internals observed across the 17 compactions: median kept tail was `~24.9K` tokens
(up to `39.2K`), and at `20-28-02` `21:36` a raw `1.29 MB` `read` entry sat in the stored kept tail
while `output-cap.ts` kept the model-bound wire prompt at `32,518` tokens.

## 4. Harness comparison: Pi `1.10.0` vs. OMP `19.5.1`

- **Pi (`pi-local`, binary `1.10.0`):** compacts when `contextTokens > contextWindow - reserveTokens`.
  `settings.json` sets `reserveTokens: 151388` for `local-360k` (`360,448 - 151,388 = 209,060` =
  `58.0%`; `216269` / 40% until 2026-12-13) and `157286` for `local-262k` (`40.0%`), with `keepRecentTokens: 20000`.
  [`session-bar.ts`](../../harness/pi/agent/extensions/session-bar.ts) reads `settings.json`
  dynamically so the footer gauge stays accurate.
- **Pi `newSession()` API:** `ExtensionCommandContext` (commands only) exposes `newSession()`,
  `fork()`, and `navigateTree()`, whereas event handlers receive `ExtensionContext` without
  `newSession()` to prevent deadlocks. Autonomous new-session handoff requires the documented
  indirection (`agent_settled` → `pi.sendUserMessage("/auto-handoff", { expandPromptTemplates: true })`,
  migrating `todo.ts` state via `setup` and sending kickoff via `withSession`).
- **OMP (`omp 19.5.1`):** sets global `thresholdPercent: 35`, overriding `local-360k` to `"40%"` and
  `local-262k` to `"f210000"` (`210,000`), with `methodOrder: [shake, handoff]`,
  `asyncEnabled: false`, and `handoffSaveToDisk: true`. Binary inspection confirms OMP's `handoff`
  runs **in-place** as a compaction mode inside the same session; `/new` is manual, and the only
  rollover tool (`new_context`) is experimental and off by default. Seven OMP `local-262k` sessions
  (`744` turns, up to `211,471` tokens, 0 compactions) showed `11` loop fires (**1.5%**).

## 5. Offline replay results and landed fix (2026-12-13)

The 81-request offline replay across `L734`, `L786`, and `L857` (`5` replicates per arm + `3`
Turn-2 probes; [`results/20261213-pi-local-compaction-replay/`](../../results/20261213-pi-local-compaction-replay/README.md))
selected **`strip-stub-last`** over both `keep-last-1` and bare `strip-all`:

| Arm (`n = 15`) | Loop fires | `let me reconsider` total (mean / max) | Mean `<think>` chars (`>0` turns) | `#3325` `{}` args | Valid `tool_calls` | Mean wall (s) |
|---|---:|---:|---:|---:|---:|---:|
| `unstripped` | 3 / 15 | 121 (8.07 / 17) | 5,630.8 (15/15) | 0 | 15 / 15 | 9.62 |
| `keep-last-1` | 1 / 15 | 83 (5.53 / 20) | 3,360.5 (11/15) | 0 | 15 / 15 | 5.49 |
| `strip-all` | 0 / 15 | 0 (0.00 / 0) | **0.0 (0/15; T2 locked 0/3)** | 0 | 15 / 15 | 2.10 |
| `strip-clean-head-last` | 0 / 15 | 28 (1.87 / 7) | 3,487.5 (13/15) | 0 | 15 / 15 | 6.02 |
| **`strip-stub-last`** | **0 / 15** | **7 (0.47 / 6)** | **1,522.7 (10/15)** | **0** | **15 / 15** | **3.91** |

- `keep-last-1` failed because the newest kept turn carries active rumination (`L786` hit `20×`;
  `L857` rose to `29` vs. `22` unstripped).
- Bare `strip-all` locked `3/3` Turn-2 probes (`L734`/`L786`/`L857`) at `think=0` because
  `amd-engine` renders stripped assistant turns as `<think></think>` (`http.rs:1119`), silently
  suppressing thinking for the rest of the epoch.
- **`strip-stub-last` landed in [`core.ts`](../../harness/pi/agent/extensions/thinking-loop/core.ts)
  and [`thinking-loop.ts`](../../harness/pi/agent/extensions/thinking-loop.ts):** keeps `40%`
  compaction and `keepRecentTokens: 20000`, freezes `epochWatermark` on `session_compact` (and
  advances it once on a loop-detector hit, never per-turn; resets on `session_start`/`session_tree`),
  and places `CLEAN_THINKING_STUB` (normalized to `reasoning_content` / supported plain signature,
  gated so non-thinking tails never gain synthetic thinking, and frozen via `frozenStubIndex` when
  the `#3325` tripwire latches) on the last thinking-capable assistant message below `limit` when no
  human `role === "user"` turn follows it.
- **Fallback criterion:** build an autonomous Pi new-session handoff extension only if post-patch
  chained sessions still show >3% bursts tied to growing summaries.
