# Real coding-agent traffic

What the October 2026 profile (`qwen38-iq3s-mtp` / `262k-q8q51-mtp`) spent its time on when a
coding-agent harness drove it, as opposed to synthetic benchmarks. For the current `qwen4-sc117-amd`
/ `360k` `pi-local` compaction and loop audit (1,736 turns, 2026-12-13), see
[`pi-local-compaction.md`](pi-local-compaction.md). Log and session analysis only: no new GPU run.

## Current conclusion (2026-10-01)

- **Long sessions lose prefill time to full cache misses** (2026-10-01, 5.8-hour session at the
  then-configured 75% threshold, later changed to 70%): prefill was 35% of server busy time, not
  the 10.8% of the 2026-09-28 logs. Six
  requests at ~172K and ~193K depth reused 0 cached tokens with no compaction before them and
  re-processed the whole context (381-456 s each, 42 min in total). **Cause (found 2026-10-03):
  the harness's speculative compaction ran on the same single local slot** and queued the main
  agent behind it — see "Root cause" below. Decode speed and MTP acceptance (0.66) match earlier
  data.
- **Reasoning dominates generated output**: ~78% of output characters are thinking at
  `--reasoning-effort medium` (1,301 agent turns). Mean output is ~1,080 tokens per turn, p90
  2,744. `--reasoning-effort low` would be the largest speed lever, but it is **not pursued**:
  quality has priority over speed for this workload (see `docs/DECISIONS.md`, 2026-09-30).
- **MTP acceptance with real agent traffic at temperature 1.0: 0.66** (186,582 drafted tokens),
  vs. 0.71 on the synthetic temperature-0 depth benchmark at 240K fill. The gap is small and does
  not change the n=3 choice.
- **Tool-call loops are rare**: 2.6% of 1,551 tool calls exactly repeat an earlier call in the same
  session (same tool, same arguments), and most of those are legitimate polling of a
  state-machine CLI. Only 1 back-to-back identical call. The longest turns are long but
  **non-repetitive** reasoning (e.g. 484 of 502 thinking lines unique in a 21,022-token turn), so
  the data shows over-long reasoning, not degenerate loops. One turn hit the harness's
  `max_tokens` (32,768) with nothing usable stored; the cause can't be recovered from the session
  file.
- **omp's base prompt is ~14.5K tokens, down from ~32K** (Gentle Shell's is ~33K: see
  "Gentle Shell base prompt" below): the ~32K figure in
  [`memory.md`](memory.md#prompt-cache-reuse-and-context-checkpoints-2026-09-29) came from the
  harness version in use until 2026-09-29. After the harness update (omp v18.4.4) the first request
  of a session is ~14.5K tokens, so the known checkpoint-miss cost drops from ~42 s to roughly
  ~19 s (estimated at the ~770 tok/s cold prefill rate, not measured).
- **Compaction is a full re-process on this hybrid model**: each of the 14 measured compactions
  cost a median ~83 s before the next turn could start, plus the summary's own generation. See
  "Compaction cost on this hybrid model" below.
- **No server config change.** Pending A/Bs: "Open A/B tests" below.

## Data and method

- **Server logs**: the two `scripts/launch.py --background` logs of 2026-09-28 (b11160
  `hip-kvmix`, exact adopted profile flags, `--reasoning-effort medium`). Parsed from the server's
  own `print_timing` lines: `prompt eval time`, `eval time` and `draft acceptance`.
- **Harness session files**: 31 sessions of one coding-agent harness (omp), 2026-09-25 to
  2026-09-30, keeping only the 1,301 assistant turns served by the local profile. Per turn: depth
  (`usage.input + usage.cacheRead`), output tokens, content blocks (thinking / text / tool call)
  and stop reason. The sessions mix a main agent and subagents, on one user's workload (a video
  editing pipeline plus general coding).
- **Base prompt**: the harness's first request was captured by pointing an isolated copy of its
  configuration at a dump-only HTTP stub on another port (no model loaded), then counted with the
  harness's embedded Qwen 3.5+ tokenizer (`omp toks`). The request carries no sampling parameters
  (only `max_tokens` and `chat_template_kwargs.enable_thinking`), so the server's `--temp`/`--top-p`
  and any penalty flags are what actually apply.

### Server time split (2026-09-28 logs)

| Log | Requests | Prefill | Generation | Gen tok/s | Prefill share | MTP acceptance | Max context |
|---|---:|---:|---:|---:|---:|---:|---:|
| Morning | 73 | 218 s / 99,237 tok | 2,006 s / 78,146 tok | 39.0 | 9.8% | 0.668 | 148,837 |
| Afternoon | 228 | 334 s / 147,812 tok | 2,541 s / 107,181 tok | 42.2 | 11.6% | 0.655 | 116,743 |
| **Total** | **301** | **552 s** | **4,547 s** | | **10.8%** | **0.660** | |

### Harness base prompt (first request of a session, Qwen tokenizer)

| Part | Tokens |
|---|---:|
| System prompt | 7,818 |
| Tool schemas (12 tools) | 5,501 |
| Injected context (skill bootstrap, date/cwd reminder) | 1,182 |
| **Total** | **~14,500** |

The same capture from a different project directory gave ~13,900 tokens. Before the harness update
the server logs show 32,076 and 32,137 tokens for the same first request.

### Gentle Shell base prompt (2026-11-17, single capture)

Gentle Shell 4.8.0 (gentle-pi 4.8.0 on Pi 1.5.2), provider `local-262k`, RDD on, codemode off. Captured by
serving a throwaway HTTP endpoint on `127.0.0.1:8080` that stores the request body and returns 500, then
running `gentle-shell -- -p "hi" --provider local-262k --model local-262k`. Tokens are bytes divided by
~4.78, calibrated against the ~31.5-34.1K first-request sizes in six `llama-server` logs of
2026-11-07/09 (estimate; not counted with the Qwen tokenizer).

| Part | Bytes | ≈ Tokens |
|---|---:|---:|
| Skill catalogs: Pi's `<available_skills>` (38) + gentle-pi's "Effective session skills" table (135 rows) | ~50,500 | ~10,500 |
| Tool declarations (44 tools) | 47,091 | ~9,800 |
| Review (RDD) execution contract | ~10,000 | ~2,000 |
| Workflow, orchestrator, persona, project `AGENTS.md`, rest | ~50,000 | ~10,500 |
| **Total** | **157,654** | **~33,000** |

- At the 35% compaction threshold (91,750 tokens) the base prompt leaves ~58K tokens of work per
  compaction cycle.
- The 135-row table indexes skills from other harnesses' homes (`~/.hermes`, `~/.claude`, `~/.codex`,
  `~/.pi`) for subagent delegation. `GENTLE_PI_NO_SKILL_REGISTRY=1` (or `--no-skill-registry`) drops it:
  the same capture gives 122,713 bytes, ~25.7K tokens (-22%), with the 38 Pi-loaded skills kept.
- The request carries `chat_template_kwargs: {"enable_thinking": true, "preserve_thinking": true}`.
- Single capture, one user's skill set; the table size depends on what is installed in those homes.

### Agent turns by depth (31 sessions)

Wall tok/s = output tokens / turn duration, so it includes time to first token (prefill and any
cold re-process); it is lower than the server's pure generation rate.

| Depth | Turns | Mean output tokens | Thinking share (chars) | Wall tok/s |
|---|---:|---:|---:|---:|
| 0-32K | 156 | 1,250 | 87% | 24.1 |
| 32-64K | 280 | 1,034 | 78% | 31.9 |
| 64-96K | 342 | 1,047 | 74% | 34.4 |
| 96-128K | 330 | 1,044 | 81% | 29.2 |
| 128-160K | 192 | 1,087 | 73% | 19.1 |
| 160-192K | 1 | 7,416 | 91% | 23.6 |

- 1,301 turns, 1.40M output tokens; output characters are 78% thinking, 19% tool-call arguments,
  3% visible text.
- Stop reasons: 1,227 tool use, 25 stop, 44 error, 4 aborted, 1 length. All 44 errors are the
  harness failing to connect (server not up yet), not model failures.
- 14 compactions across these sessions; deepest turn 169,482 tokens.
- Wall tok/s falls from ~34 at 64-96K to ~19 at 128-160K, consistent with the decode slowdown with
  depth in [`depth.md`](depth.md).

## Limitations

- Thinking share is measured in characters, not tokens (the ratio is close, since both are
  English-dominated text).
- A "repeat" is an exact match on tool name and arguments; a loop that varies its arguments
  slightly is not counted, and legitimate polling is.
- One harness and one user's workload; the base-prompt figure is specific to omp v18.4.4 and its
  configured tools and skills.
- The runaway `max_tokens` turn stored an empty tool-call body, so whether it was degenerate
  repetition is unknown.

## Compaction cost on this hybrid model (2026-09-30)

All 14 compactions in the sessions above ran at the harness's then 60% threshold (~157K). 13 used
the harness's `handoff` method (an LLM-written summary replaces the history) and 1 used `soft`.

| Measure | Value |
|---|---|
| Context before → after | ~157K → 46K-67K tokens (one outlier to 26K) |
| Time to first token of the next turn | 36-106 s, median ~83 s |
| Summary length | 7,659-28,082 characters, typically ~16K (~4K tokens) |

- **Every compaction is a full re-process of what is kept.** Qwen3.8 is hybrid (48 Gated DeltaNet
  layers): its recurrent state can't be rolled back to an arbitrary position, and a rewritten
  history has no matching context checkpoint, so the server re-processes the whole kept context.
  The ~83 s median matches re-processing ~55K tokens at the ~660-770 tok/s cold prefill rate.
- **The summary itself costs generation time on top**: ~4K tokens at the ~20 tok/s decode rate
  near 157K is roughly 3-4 minutes. This is an estimate: the harness doesn't store the summary
  request's timing.
- **An in-place reduction (the harness's `shake` method: old tool results replaced with
  recoverable `artifact://` references, no LLM call) does not avoid this.** It rewrites old history
  too, so it also forces a full re-process — of a larger kept context. Freeing ~50K of ~190K would
  mean re-processing ~140K tokens, roughly 4-5 minutes at the ~450-550 tok/s prefill rate expected
  at that depth. That is estimated, not measured. It skips the summary generation, keeps more exact
  detail, and leaves the session deeper, so decode is slower and the next compaction comes sooner.
  Whether that beats `handoff` is an open A/B test, not something the numbers above settle.
- **A later threshold means fewer compactions but more turns in the slowest band.** Wall tok/s in
  the table above falls from ~34 at 64-96K to ~19 at 128-160K. Each avoided compaction saves
  roughly 5 minutes (summary plus re-process) and one lossy summary.
- **Neither 60% nor any other threshold has a special basis.** Context rot is documented as
  continuous with input length (Chroma "Context Rot"; Du et al. 2025, see `docs/SOURCES.md`), and
  compaction is lossy. The Qwen3.8 card evaluates its agentic coding benchmarks with the Claude
  Code harness and a 256K context window. That shows the model is meant to run agents in a 256K
  window. It does not show that a nearly full window works as well as a half-full one: the window
  size is not the fill level, and the harness compacts on its own.
- **Harness threshold changed to 75% (~196K) on 2026-09-30.** This is an operator choice, not
  based on a measurement here. The data above predates it.
- **Harness threshold changed to 70% (~183K) on 2026-10-01**, an operator choice after the
  full-miss audit below. It sits above the ~172K miss depth and below the ~193K one.
- **Workload shape**: the local model runs as the harness's main agent, carrying out an already
  documented, detailed plan for hours. Compaction is therefore automatic (`handoff` on threshold),
  not a manual `/handoff`. The harness's `handoff` summarizes into the same session; it does not
  open a new one.
- **`compaction.handoffSaveToDisk` enabled on 2026-09-30**: each automatically triggered handoff
  now also writes `handoff-<ISO timestamp>.md` to the session's artifact directory, so the state
  each compaction kept is recoverable from disk. Manual `/handoff` is not written by this setting.
  No runtime cost.

## Full cache misses in a long session (2026-10-01)

Evidence: [`results/20261001-agent-session-audit/`](../../results/20261001-agent-session-audit/README.md)
(server counters plus the harness session file; no server log, the server ran in the foreground).

- 344 main-agent turns, 3 compactions, deepest context 201,519 tokens. Server busy 96% of uptime;
  32.9 tok/s mean decode, 433 tok/s mean uncached prefill, 94.2% of prompt tokens served from cache.
- Six turns were a full re-process with no compaction before them: the prompt was the previous one
  plus ~1K tokens, yet cache read was 0. Two per compaction epoch, at ~172K and ~193K. Together
  2,512 s, against 162 s for the three post-compaction re-processes.
- Not yet explained on 2026-10-01 (explained 2026-10-03, see "Root cause" below). Hypotheses then: the harness rewrites a message older than the oldest of the 4
  kept context checkpoints (`--ctx-checkpoints 4`), or checkpoint placement leaves no checkpoint
  before the divergence (since llama.cpp PR #22929 the server checkpoints before the latest user
  message and otherwise only every `--checkpoint-min-step` = 8,192 tokens). The 2026-09-29 test in
  [`memory.md`](memory.md#prompt-cache-reuse-and-context-checkpoints-2026-09-29) found 4 and 32
  checkpoints equal for warm turns but did not cover this pattern.
- The 2026-09-28 sessions at the then 60% threshold (~157K) show no such misses: prefill was 10.8%
  of server time and context never passed 149K. Both miss depths lie above 157K, so a lower
  threshold may avoid them — a correlation across two days, not a test.
- Next step: `scripts/launch.py` now always writes a log (2026-10-01). When a miss repeats, read
  where the prompt diverged: near the start means the harness changed early content and more
  checkpoints can't help; mid-context means test `--ctx-checkpoints` 16 (open A/B 3 below). The
  ranked hypotheses and the log-classification step are in the
  [hypothesis review](../ENGINES-EXPERIMENTS.md#hypothesis-review-2026-10-03-no-runs).

### Root cause: speculative compaction on the local slot (2026-10-03)

Log and session-file correlation, no GPU run.

- All six full misses coincide to the minute with the harness's "Speculative compaction armed"
  events. omp 18.5.0's speculative compaction (`asyncEnabled`, default true) generated the
  `handoff` summary with the session model on the single local slot; with
  `maxInFlightRequests: 1` the main agent queued behind it (15 waits of 368-837 s). This happened
  twice per compaction epoch (~172K and ~193K): the first summary is discarded when the context
  grows by more than `keepRecentTokens` (20,000). The summary request replaced the slot's KV, so
  the main request then re-prefilled from 0. The server-side host prompt cache did not cover it
  ([`memory.md`](memory.md#host-prompt-cache-eviction-with-a-side-request-2026-10-03)).
- **Operator change 2026-10-03** (harness settings, not a server change): for the local model,
  `compactionModel` points to a cloud model and `compaction.methodOrder` is
  `[soft, handoff, shake]` (`soft` = "Summarize in place with a compaction model"; the model's
  `compactionModel` is the first candidate); `asyncEnabled` back at its default. Trade-off: the
  session history is sent to the cloud compaction model.
- Effect measured on the first session after the change ([below](#first-session-after-the-compaction-change-2026-10-03-evening-single-session)). Success criteria: no in-flight wait > 60 s, no
  full miss outside a compaction, and no compaction summary request on the local server.

### Remaining miss classes after the compaction change (2026-10-04, single session)

Server log and session-file correlation from one real session; no GPU run.

- **The only full miss outside a compaction came from the harness side**: a user-installed
  bootstrap extension injected an ephemeral ~1K-token (1,036) user message right after the
  compaction summary, but only until the first `agent_end`. The next request rendered without it,
  so the prompt diverged right after the summary (logged `f_keep` 0.152, ~16.7K reusable tokens out
  of 110,200) and 110,176 tokens were re-processed (200.7 s). Disabling the extension removes this
  miss class.
- **Post-compaction first requests reused 0 tokens** although ~13.9K tokens of system prompt and
  tool schemas are shared with the previous epoch: with `--ctx-checkpoints 4`, the oldest
  checkpoint, the one covering that shared prefix, is the first evicted as the session grows
  (`tools/server/server-context.cpp:2469-2477` at b11371). Keeping it would save an estimated
  ≤~16 s per compaction; not tested.

### First session after the compaction change (2026-10-03 evening, single session)

Log and session-file correlation, no GPU run. Method: `python3 scripts/cache_misses.py <log>` plus
the harness session file. Server log started 2026-10-03 21:09 local; one slot, one session on the
local provider (344 assistant messages).

| Class | Requests | Prefill tokens | Prefill s |
|---|---|---|---|
| Full reuse | 325 | 243,235 | 841 |
| Partial | 12 | 27,996 | 83 |
| Compaction | 2 | 78,718 | 108 |
| Miss | 2 | 159,130 | 282 |
| LRU-selected (includes the startup request) | 8 | 408,818 | 830 |

- **Two of three compactions met the criteria**: the ones with a cloud summary (21:02Z and 00:05Z
  UTC) show no local summary traffic.
- **The three full re-prefills outside a compaction are the bootstrap-extension class** described
  [above](#remaining-miss-classes-after-the-compaction-change-2026-10-04-single-session): two logged
  as `miss` (`f_keep` 0.173 and 0.481) and one LRU-selected (193,953 tokens, 453.7 s). In each, the
  first prefill pause after the compaction summary sits exactly 1,036 tokens earlier than in the
  previous request. The oldest surviving context checkpoint was above the common prefix each time,
  so nothing could be restored. The extension was disabled on 2026-10-04.
- **One compaction summary ran on the local server (inferred)**: the 22:15Z UTC compaction is
  preceded by two LRU-selected requests with no matching entry in the session file, 140,101 tokens
  in / 5,442 out (435.6 s, evicting a 9,690-MiB host prompt-cache entry) and 14,272 in / 512 out.
  Request bodies are not logged, so this is an inference: the model's `compactionModel` pointed to a
  cloud model since before the session started, and that compaction's short summary is empty. Cause
  of the fallback unverified. This fails the "no compaction summary request on the local server"
  criterion once in three compactions.
- **Reasoning is retained (T21)**: in both real logs, 96% of LCP-selected requests have `f_keep`
  1.000 (325/341 on 2026-10-03, 676/707 on 2026-10-04). Every token of the previous request,
  generated reasoning included, is a prefix of the next prompt, so the harness sends reasoning back
  and the server reuses it. Partial reuse (`f_keep` 0.95-0.999; 12 and 24 requests) loses ~87-3,755
  tail tokens and costs 83 s and 162 s of prefill (5-7% of prefill seconds); cause not identified.
- **Post-compaction first requests re-prefill from 0 in both logs** although they share ~13.9K
  tokens (system prompt + tools) with the previous epoch: the input for the checkpoint-coverage test.
- **Requests selected by LRU (LCP similarity under 0.1) log no `f_sim_best`/`f_keep`**, so a
  similarity-only scan misses them; `scripts/cache_misses.py` counts them.
- **Prefix-diff tooling**: b11454 still reads `LLAMA_SERVER_SLOTS_DEBUG` and
  `LLAMA_SERVER_SLOTS_N_DIFF` at startup (`tools/server/server-context.cpp:1011-1012,1459-1472` at
  b11454).

### Session of 2026-10-10: misses from goal mode and a local handoff (single session)

Server log and session-file correlation, no GPU run (analyzed 2026-10-31). Method: `python3
scripts/cache_misses.py <log>` plus the harness session file. One omp session on the local provider
(425 assistant turns, no local subagents), b11454 + PR #29509 engine (in use 2026-10-06 to 2026-10-18), `--ctx-checkpoints 4`.

| Class | Requests | Prefill tokens | Prefill s |
|---|---|---|---|
| Full reuse | 377 | 396,276 | 1,081 |
| Partial | 40 | 105,484 | 283 |
| Compaction | 6 | 314,318 | 467 |
| Miss | 3 | 208,851 | 382 |
| LRU-selected (includes the startup request) | 2 | 108,928 | 169 |

- **The `soft` compactions worked as intended**: five ran on the cloud compaction model at 184-191K, each
  followed by one re-prefill of the kept context (62-115 s), the expected cost on this hybrid model.
- **Entering omp's goal mode cost two full re-prefills** (129.5 s and 137.4 s, 78,906 and 82,490 tokens):
  goal mode started 2 min after a compaction, injected a hidden `goal-mode-context` message, and the
  session recorded a new `system-prompt-digest` on the second request, so the prompt diverged at ~8.4K
  tokens (`f_keep` 0.103). The system-prompt digest was otherwise constant for the whole session.
- **One `handoff` compaction at 110,488 tokens** (method order `soft, handoff, shake`) followed leaving goal
  mode; the server shows a 115,979-token request at that moment (216.4 s, `f_keep` 0.258), which matches a
  summary generated on the local slot. Inference: the session file does not record which model wrote the
  handoff summary. omp's `handoff` uses the session model, the live prompt-cache key and the pinned base
  system prompt (omp `compaction.md`, "Handoff generation"), so it can normally extend the cached prefix;
  here the goal-mode system prompt differed from the base one, so it could not (inference).
- **Harness note (2026-10-31, docs only)**: omp's `shake` elides old tool output locally with no model call,
  and `soft` tries the model's `compactionModel` first (a cloud model in this setup). Pi 1.4.0 (gentle-shell)
  summarizes a text serialization of the history with the session model (pi `docs/compaction.md`), which on
  the local slot means a fresh prefill of that text; not measured.
- **No miss came from other injected messages**: the visible `advisor` and `async-result` messages and the
  hidden `mid-run-todo-nudge` messages are appended and were followed by full reuse.
- Avoidable this session: ~483 s of the 2,382 s of prefill (20%). Toggling goal mode right after a
  compaction keeps each such re-prefill at the smallest context.

### Multi-turn prefix reuse with reasoning (2026-10-03)

When the client sends `reasoning_content` back, turns 2-4 process only 18-20 new tokens on b11160
and b11371 (servers log "chat template supports preserving reasoning, it is enabled by default").
A client that drops reasoning makes the server re-process the previous answer every turn —
[`results/20261003-b11371-mtp-draft-sampling/`](../../results/20261003-b11371-mtp-draft-sampling/README.md).

### Sessions of 2026-11-05/06: host-cache thrash and the lost shared prefix (four logs)

Log analysis only, no GPU run (2026-11-06). Method: `python3 scripts/cache_misses.py` on the four
`huihui-iq3s-mtp-262k-q8q51-mtp-2026110{5-213901,5-221907,6-113531,6-144605}.log` server logs (v0.9.0 +
`q5_1` patch, `-np 1`, `--ctx-checkpoints 4`, `--cache-ram 12288`, 31 GB host RAM). Which clients sent the
requests is not in the log.

| Log | Full | Partial | Compaction | Miss | LRU | Prefill s, miss + LRU | Shared prefix lost (requests, s) |
|---|---|---|---|---|---|---|---|
| 1105-213901 | 23 | 8 | 1 | 1 | 6 | 139 | 1, 119 |
| 1105-221907 | 111 | 17 | 2 | 1 | 19 | 1,114 | 2, 155 |
| 1106-113531 | 189 | 19 | 3 | 3 | 10 | 687 | 5, 458 |
| 1106-144605 | 195 | 40 | 10 | 1 | 2 | 95 | 10, 844 |

Labels are those of `cache_misses.py` after its 35% compaction rule (same day). With the earlier
under-half rule the compaction/miss counts were 0/2, 2/1, 1/5 and 2/9, and miss + LRU 258, 1,114, 858
and 792 s.

- **Large LRU prefills: cold prompts, not proven evictions.** In 1105-221907 a client whose conversation grew
  to 160-184K (above the ~35% compaction point, so probably not omp or Gentle Shell) alternated with
  76-123K prompts that were always re-processed in full (e.g. 108,014 tokens, 204.8 s; 122,598 tokens,
  240.8 s; LRU prefill 611,290 tokens and 1,094 s in that session). The large conversation was restored
  from the host cache each time (24-1,901 new tokens). The 76-123K prompts are not monotonic and no
  eviction of their size precedes them, so they look like new conversations rather than evicted ones.
  Cache loads and saves log only at trace level, so this stays unproven; a larger `--cache-ram` (R8) is
  not justified by these logs
  ([ENGINES-EXPERIMENTS.md](../ENGINES-EXPERIMENTS.md#candidates-from-the-rdna-fast-fork-2026-11-06-not-run)).
- **Compactions re-process the ~26-28K shared prefix.** 18 requests (all four logs) matched 26-29K tokens
  of the slot (system prompt and tools) yet re-processed the whole prompt: 984,474 tokens and 1,575 s in
  total, 46-70K tokens and 70-119 s each. Most follow a slot of ~92K, the ~35% compaction threshold
  (two in 1106-113531 diverged at 60-70K without shrinking). No checkpoint covered the shared prefix any
  more, as on [2026-10-04](#remaining-miss-classes-after-the-compaction-change-2026-10-04-single-session).
  The checkpoint exists at first: each post-compaction prefill creates one at position 28,025, and FIFO
  eviction erases it as the session grows (`erasing old context checkpoint (pos_min = 28025` at
  1106-144605 lines 248, 740, 1092, 1504, ...), before the next compaction needs it.
  Keeping that checkpoint (R2) would skip the 503,809 shared tokens (51% of that prefill; estimated
  ~9 min at the ~900 tok/s of a shallow prefill, not measured). `cache_misses.py` labelled most of them
  `miss`, because its `compaction` class needed the new prompt under half the old one, which a 35% threshold
  no longer produces. It now also labels `f_keep` < 0.5 with a new prompt under 0.7 of the old slot as
  `compaction` (16 of the 18; the two that did not shrink stay `miss`) and prints a "shared prefix lost"
  line (LCP >= 20,000, prefill >= 0.9 x new prompt). On these four logs that line gives the same 18
  requests, 984,474 tokens and 1,575 s as the manual count above: the 20K floor admits no request below the
  26-29K LCPs, and the 0.9 floor excludes only small tails (e.g. 4,732 of 74,358 tokens at 1106-113531
  line 2981).
- **No sign of dropped reasoning (R1)**: partial requests reuse 97-99.9% of the slot. Hermes' local source
  sends `reasoning_content` back for a `custom` provider on `chat_completions`
  (`~/.hermes/hermes-agent/agent/message_sanitization.py`, `apply_reasoning_content_policy`); not confirmed
  on the wire.

### Compaction replay: `--ctx-checkpoints` 4 vs. 10 (2026-11-06)

`bench/compaction_replay.py` replays the shape above (28K system prompt, +4K turns, compaction to a
16K summary at 35% of 262K; 4 epochs) on `huihui-iq3s-mtp`. With 4 checkpoints the system-prompt
checkpoint was erased in every epoch and each post-compaction request re-processed 48,030 tokens
(70 s); with 10 it re-processed 20,025 (33 s) and no checkpoint was erased; warm turns equal within
2.6%; peak RssAnon 13.0 vs. 11.5 GiB. Adopted as the default
([`results/20261106-ctx-checkpoints-replay/`](../../results/20261106-ctx-checkpoints-replay/README.md),
[DECISIONS](../DECISIONS.md)). Still open: sessions that grow past ~110K before compacting.

### Nib profile: re-reads, `--slots 2` and drafter rounds (2026-11-25)

Two production sessions on `262k-nib` (Nib `2e16cf0`, 60 agent turns): 88.8% of prompt tokens came from cache, and
prompt reading was 23.2% of server time (48.5% without the two reasoning loops at the cap). Nine turns re-read more
than 10K new tokens, 106 s of the 125 s of reading; seven of them re-read the whole 32-72K prompt (9.5-23.1 s).
`--slots 2` does not keep a second agent's prefix on this build: an A→B→A run with two ~63K prompts put every
request on slot 0 with 0 cached tokens (20.3 s each), same as `--slots 1`, because a request arriving alone takes
the solo fast path, which always uses slot 0 (where the HIP graph and the drafter live). A DSpark round costs ~1.6 ms of drafting
and 16-20 ms of verify, at 2.6-3.6 tokens per round from 8K to 68K. A request with `mtp: false` drops to 6.7-10.2 tok/s on a short prompt
and ~0.4 tok/s at 8K, so the drafter is the fast path on this build, not an add-on. Detail:
[`results/20261125-nib-agent-levers/`](../../results/20261125-nib-agent-levers/README.md).

## Open A/B tests

Four arms, all gated on the fixed coding-task suite: compaction threshold (superseded for `qwen4-sc117-amd` / `360k` by [`pi-local-compaction.md`](pi-local-compaction.md), which keeps 40% over 35%), compaction
method order (`handoff`-first vs. `shake`-first; the operator moved to `soft`-first on a cloud
compaction model on 2026-10-03, see "Root cause"), context checkpoints (4 vs. 16, only after a logged
mid-context divergence) and presence penalty (0 vs. 1.0, only if loops are observed). Suite,
controls, metrics and order: [ENGINES-EXPERIMENTS.md](../ENGINES-EXPERIMENTS.md#end-to-end-quality-and-reliability-before-tuning-2026-10-02-proposed-not-run).

## Speed levers at depth (2026-09-30)

Rewritten 2026-10-03 from the 5.8-hour session audit (shares are of server busy time,
[`results/20261001-agent-session-audit/`](../../results/20261001-agent-session-audit/README.md));
the argument behind each row is in the [hypothesis review](../ENGINES-EXPERIMENTS.md#hypothesis-review-2026-10-03-no-runs).

| Lever | Share of session time it touches | Expected effect | Status / plan item |
|---|---|---|---|
| Full cache misses (six whole-context re-processes) | 13% of busy | At most the recorded miss time is recoverable; a fix's cost and task-wall benefit remain unknown | Diagnose from the server log first — T20 |
| `preserve_thinking` / context growth | Retained reasoning-token share unknown | Potentially shallower context, but extra prefill/reasoning and quality loss can offset it | Inspect actual requests/rendering first; keep vendor default — T21 |
| Thinking length, `--reasoning-budget` | ~78% of output characters, not tokens | Fewer tokens are possible, not proven quality-preserving | Conditional on empty-content/length trigger, then coding-suite gate — T04 |
| `--reasoning-effort low` | Reasoning output; token share unmeasured | May shorten answers but also increase failures/retries | Not pursued (quality first) |
| Prefill: new tool-output volume, graph optimization, engine changes | 35% of busy | Less work or higher throughput; throughput gain is not equal to time saved | Emission A/B T25; T07; routine engine update |
| Decode kernel, GQA-6 FlashAttention on RDNA3 | 65% of busy, more at depth | Unmeasured roofline opportunity, not a task-speed forecast | Profile actual MTP shapes first — T27, then T11 |
| n-gram stacked on MTP, for code | Decode on code turns (the slowest band) | Higher acceptance on repeated code; measure ms/token, not acceptance | T08 / T09 |
| KVMem | Decode at depth | Bounded active attention; retrieval risk | Plan item 6, pending the real-agent run — [ENGINES-EXPERIMENTS.md](../ENGINES-EXPERIMENTS.md#kvmem-trial-round-2-and-final-round-2026-09-30-not-adopted) |
| Remaining small flag sweeps (`-ub`, draft thresholds) | Not measured as a session share | Low-priority hypotheses, not a guaranteed <5% bound | Existing outcomes and unmeasured values — [TRIED.md](../TRIED.md) |

Current execution order, new hypotheses and calculated busy-time bounds:
[`ENGINES-EXPERIMENTS.md`](../ENGINES-EXPERIMENTS.md#executable-optimization-queue-review-2026-10-03-not-run).

## History

- **2026-09-30, superseded 2026-10-01 for long sessions.** Generation dominates wall time, not
  prefill: 89% of server time is generation, 11% prefill (301 requests, two server logs). Prefix
  caching already keeps prefill small, so speed work should target generated tokens and decode
  speed at depth, not prompt processing.
- **2026-10-01, superseded 2026-10-03.** "Six requests at ~172K and ~193K reused 0 cached tokens
  with no compaction before them. Cause open." Root cause: speculative compaction on the local slot
  (see above).
