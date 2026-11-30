# Engine experiments and watchlist

Live plan, open trials and upstream items being monitored. Nothing here is adopted; the builds actually in
use, with pinned versions and SHA256, are in [`ENGINES.md`](ENGINES.md), and tried-and-not-adopted results are
in [`TRIED.md`](TRIED.md). Proposed experiments below are not local results unless explicitly marked as run.
Finished, superseded or rejected write-ups (PR #29509 trial, the 2026-10-03 queue, the quality plan, the
hypothesis review, fork vs. upstream, dated version checks) are in
[`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md); headings below that point there
keep older links working.

## Experiment queue (2026-11-29)

The execution order now. Replaces the [2026-10-18 plan](#current-plan-2026-10-18) as the current order; that plan's
rules for every step still apply. Scored by expected impact (I), risk to the working setup (R), effort (E) and
chance of a useful answer (U), each 1-3; priority = I + U - E - R. One GPU job at a time; every arm runs against
the production arm **in the same session** on an idle host (no `ffmpeg`/VAAPI render: it shares the GPU; load and
`pgrep ffmpeg` go into `raw/conditions.txt`). Runner: `results/20261129-inkling-engines/raw/run.sh <arm>
[speed|quality]` and `raw/queue.sh <arm>...` (depth sweep 7.8K/33K/134K/258K, 256 tokens, median of 2, production
sampling).

| # | Experiment (one variable) | Arm / command | I R E U | Gate to adopt | State |
|---|---|---|---|---|---|
| Q1 | nib `main` `9c32475` (PR #16 decode-deadlock fix, PR #13 VGPR spills) + thinking-cap patch vs. production `2e16cf0` | `queue.sh nib-prod nibmain`; then `start-ab.sh ~/IA/Motores/src/nib-9c32475 10` | 3 1 1 3 | Speed within noise or better at all four depths, 0 start failures in 20 starts, GSM8K >= 186/192 | **adopted 2026-11-29** (DECISIONS): equal decode, prefill +2-7%, GSM8K 186/192, 10/10 starts on Arch's runtime |
| Q2 | HIP runtime under nib: CachyOS `libamdhip64` vs. Arch generic 10.1 (random `hipStreamCreate`/`hipGraphInstantiate` crashes) | `start-ab.sh <nib-dir> 10` | 3 1 1 3 | Fewer failed starts with no speed loss -> `local.toml` `hip_runtime_lib` for nib launches | **done 2026-11-29**: CachyOS runtime 5/10 starts, Arch 10/10 -> launcher uses Arch's for nib |
| Q3 | Project Maya v1.1.85 `maya-ik2` on Maya-L NVFP4 (base model): FP8 cache, `IK2_ATTN_RDNA` on/off, DSpark GGUF drafter | `queue.sh pmaya-on pmaya-rdna pmaya-off pmaya-setup` | 2 1 1 2 | Beats nib-prod at >= 3 depths; cannot be default until it reads an uncensored file (PR #1332/#1361) | ready |
| Q4 | tintero v0.2.1 gfx1100 MTP presets (Maya-L, Abiray) | `queue.sh tintero-mtp-mayal tintero-mtp-abiray` | 1 1 1 2 | Same as Q3; FP4 KV long preset needs GSM8K + needles first | ready |
| Q5 | nib v0.4.0 `--ubatch 1024` (an RDNA4 FP8 claim) and dense (`--sparse-pages 0`) as references | `queue.sh nib040 nib040-ub1k nib040-dense` | 1 1 1 2 | ub1k: prefill +5% at 33K+ without decode loss | ready |
| Q6 | Quality of the 2-3 fastest arms: GSM8K 192 greedy + multi-needle 32K/128K/245K | `run.sh <arm> quality` | 3 1 2 3 | GSM8K >= 186/192, needles >= production's 35/36 | after Q1-Q5 |
| Q6b | Coding suite (6 tasks) + 68-case 240K retrieval on the default `262k-nib` (STATUS open question 1; the 27B baseline is 6/6) | `bench/coding_suite.py`, [design](#coding-suite-design-b1a-2026-10-18) | 3 1 2 3 | Records quality parity or a gap vs. the 27B; gates every quality-affecting change below | ready, after Q1 |
| Q6c | archmag3 self-distilled DSpark `mtp.safetensors` (rev `016bfa29`, sha256 `426bfcfa…`, 636 MB) drop-in on the production arm | `raw/run.sh nibmain-sd` vs. `nibmain`, same session | 2 1 1 2 | Author: tokens/step 2.90 -> 3.20, speed +1.3% median on NVIDIA. On nib the time per drafter step is ~constant (57-62 tok/s per step, [round](../results/20261129-inkling-engines/README.md)), so tokens/step should carry into tok/s: adopt with tok/s up at >= 3 depths and GSM8K >= 186 (losslessness untested upstream) | **done 2026-11-29, not adopted**: tokens/step and tok/s within noise ([round](../results/20261129-inkling-engines/README.md#self-distilled-dspark-drafter-archmag3-queue-q6c-2026-11-29-2348-0000)) |
| Q7 | Context above 262K at sparse speed: nib [PR #18](https://github.com/Chromadera/nib/pull/18) (open, `ac6a9b98`; sparse cap 1,048,576 tokens, <=262K byte-identical to `main`, 524K register mode, 1M re-read mode; gfx1100 compile-only upstream). Step 1: the 262K production arm on PR #18 (must equal Q1). Step 2: Unbound graft at `-c 393216` q8_0 / `-c 524288` q4_1 (fit estimates: [round](../results/20261129-inkling-engines/README.md)) | arm `nibpr18` + new `-c` arms, [`raw/queue-long.sh`](../results/20261129-inkling-engines/raw/queue-long.sh), needles at ~380K/~500K | 2 1 1 2 | 262K within noise of Q1; > 80 tok/s and needles >= 3/4 at the top depth -> optional `local-393k`/`local-524k` profile (the vendor and nib author both expect the model to lose track before 1M; the 262K default stays) | step 1 done: equal to `main` at 262K; step 2: 320K works, 524K `q4_1` faulted and reset the GPU -> parked until upstream fixes it or a gfx1100 report; do not run above 262K on a shared desktop ([GPU reset](../results/20261129-inkling-engines/README.md#above-262k-on-nib-pr-18-q7-and-the-gpu-reset)) |
| Q8 | Full Unbound v3 for nib (v3 NVFP4 experts L0-19 + v3 Q8_0 L20-23 + attention) | converter to nib's NVFP4 `.scale` layout | 2 2 3 1 | Refusals and GSM8K vs. the v2.1 graft | **user decision** (disk + converter work) |
| Q9 | Qwen4 27B / Qwen4 Flash day one | [new-model SOP](sop/new-model.md#qwen4-day-one-checklist), [compatibility notes](models/qwen4.md) | 3 1 2 3 | C1 gate below | blocked on release (see notes) |
| Q10 | llama.cpp engine refresh for the Qwen 27B profile (b12847+ with the `q5_1` V TILE patch rebased) | 240K pair per [update-engine SOP](sop/update-engine.md) | 1 1 2 2 | 240K pair within noise or better, FA tests pass | after Q9 decides the Qwen model |
| Q11 | Strata: no set installed; next release with gfx1100 Inkling or a Qwen4 Flash set | [strata SOP](sop/strata.md) | 1 1 3 1 | Reads files from the NVMe; beats the production Inkling arm or adds a model that does not fit VRAM | waits on upstream |

Not to re-propose (lost here, [TRIED](TRIED.md)): `-ub 1024/2048` and `-np > 1` on llama.cpp, `--spec-draft-n-max 4`,
quantized MTP draft KV, Vulkan, `GGML_CUDA_GRAPH_OPT=1`, LTO, KV `q4_0/q4_0`, `IK2_KV=fp4-global`/`fp8-global`, nib
`bdc9307`, tintero `dc52e6f` + DFlash2, Strata + GSQ-RCO on a file that fits VRAM, DFlash2 on nib (field report:
equal to DSpark, [nib #17](https://github.com/Chromadera/nib/issues/17)), nib PR #18 at 524K (GPU reset, 2026-11-29).

## Current plan (2026-10-18)

Superseded as the execution order by the [2026-11-29 queue](#experiment-queue-2026-11-29); kept for its rules and
history. Replaces the [2026-10-03 queue](archive/engines-experiments-2026.md#queue-reconciliation-and-priority) as the
execution order. Context: b11820 + native `q8_0`/`q5_1` TILE FlashAttention is the `hip-kvmix` engine in use (D1, 2026-10-23), Qwen3.8-27B tuning is
paused until Qwen4 ([DECISIONS.md](DECISIONS.md)), Strata's coding quality is unmeasured, and the coding suite
(B1) has one seed-1 baseline on the 27B; every quality-affecting A/B gates on it.

**Rules for every step.** A failed gate stops that step's line, not the plan. Results go to
`results/YYYYMMDD-topic/` plus one row in `results/INDEX.md` ([STYLE.md](STYLE.md) §8). Before any
GPU run: 272 W cap active, no GPU-heavy apps, run under `systemd-inhibit` as each bench's `--help`
shows, `BENCH_EXPECT_POWER_CAP_W=272`; one engine on `:8080` at a time. Engine paths come from
`local.toml` `[engines]`, never hard-coded. New trial IDs: check the private queue for collisions
first (T28 was already taken). Publishing a release, pushing, or editing the GitHub About needs the
user's explicit go each time.

| Step | Action | Depends on | Check | Done when / rollback |
|---|---|---|---|---|
| A1 | Engine b11718 vs. b11454 + #29509, 240K pair only. Future engine updates repeat this pair ([sop/update-engine.md](sop/update-engine.md)) | user go | Greedy text hash equal or the difference explained; tg per task | **Done 2026-10-18**: b11718 kept (prefill +1.9%, tg +1.2% / +2.5%, code -8.2% on a different greedy text), [results](../results/20261018-engine-b11718-vs-b11454-240k/README.md). Rollback: the b11454 + PR #29509 build |
| A2 | Next real agent session: `python3 scripts/cache_misses.py` on the newest `_tmp/logs/` log | a real session | Per-request reuse table | No in-flight wait > 60 s and no full miss outside compaction; one dated entry in [agent-traffic.md](measurements/agent-traffic.md) and the STATUS open question closed or kept |
| B1a | Coding suite design | — | User review | **Done 2026-10-18**: [design](#coding-suite-design-b1a-2026-10-18); gate rules in [DECISIONS.md](DECISIONS.md) (2026-10-18); the coding harness itself stays out of scope ([SOURCES](SOURCES.md#agent-harness--api-compatibility-context-only)) |
| B1b | `bench/coding_suite.py` runner + `bench/coding_suite_tasks/` | B1a | `python3 -m unittest discover -s tests`, `python3 scripts/check-repo.py` | **Done 2026-10-18**: 23 unit tests, `--verify-fixtures` and `--smoke` 6/6 without a server |
| B1c | Seed-1 baseline of the six tasks on the 27B | B1b | Pass/fail per task | **Cut to one seed-1 run 2026-10-18** at the user's request: [results](../results/20261018-coding-suite-baseline-27b/README.md). Found and fixed the whole-file-write limit (suite v2, `edit_file`); flakiness and ceiling unmeasured |
| B2 | Baseline the suite on the 27B default profile and on the Strata Coder (`local-flash-262k`, [sop/strata.md](sop/strata.md)), stopping one engine before starting the other | A1 or its "not approved" path; B1c | Pass rate per task per engine | One result folder; README "Models" row for Strata updated; STATUS open question on Strata quality closed |
| C1 | Qwen4 day one, via [sop/new-model.md](sop/new-model.md): vendor card first, quant that fits 262K with quantized KV, KV KLD vs. `f16`, depth bench, retrieval, suite. If the current engine lacks support, run the engine update first and treat it like A1 | Qwen4 release; B1c | Same measurements as the 27B rows | Adopt only if suite pass rate ≥ the 27B's with no task lost, 262K kept, and 240K tg ≥ 19.3 tok/s (the 27B's slowest 240K task); update `models.toml`, STATUS, README, DECISIONS together; keep the 27B profile for rollback. Record head dim, GQA and MTP verify width for D1 |
| C2 | Strata [tuning plan](models/strata-qwen-flash-next.md#tuning-plan-2026-10-16-not-run): F0 refresh (update Strata, re-check flags against that version), F1-F3, F4 community-config candidates | B2 | Its own per-phase metrics plus the suite | One factor at a time; the suite must not regress. A new Qwen model or quant goes through C1 first, then C2 re-bases on it |
| D1 | [T29](#new-t29-native-quantized-kv-multi-query-verify-kernel-2026-10-18-not-started) verify kernel; start with its [cheaper route](#cheaper-route-via-llamacpp-pr-30792-2026-10-22) (PR #30792 + q5_1 V loader + `ne[1] <= 8` guard), write the full kernel only if that falls short | A1 path settled; C1 shows the adopted model keeps quantized KV with an attention shape T29 covers, or the user keeps the 27B | T29's op-level and end-to-end gates | **Done 2026-10-23**: 240K tg +18-27% vs. plain b11820, identical greedy text, suite 6/6; adopted ([results](../results/20261023-d1-pr30792q51-240k/README.md)). The full T29 kernel is not needed for now. Rollback: b11718 |
| D2 | Workload items one at a time: T25 tool-output bounding, T02 compaction threshold, T24 probabilistic MTP (needs a non-greedy bench), T09 n-gram replay | B1c | The suite plus the item's own metric | Each needs its own result folder and DECISIONS row |
| Parked | T26, T23, T07, T10-T18, KVMem (T01), TurboQuant KV ([SOURCES](SOURCES.md#tinygrad-qwen38-fork-verify-kernel-references-and-turboquant-kv-2026-10-18)) | new evidence | — | Revisit only with a logged trigger or a measured bottleneck |

Order of work now: A1, B1 and D1 are done; C2's F0 (Strata v0.2.8) and the IQ2_XS install are done and IQ2_XS is
stable in mapped mode with `GPU_PINNED_MIN_XFER_SIZE` ([results](../results/20261030-strata-iq2xs-baseline/README.md)):
next B2 on IQ2_XS instead of the Coder, then the rest of C2 (F2/F4 re-based on mapped mode; F4d `STRATA_RAM_ADAPT` applies).
A2 whenever a real session happens. C1 pre-empts everything except a running measurement once Qwen4
ships. [Next batch](#next-batch-2026-10-23) lists the GPU runs that remain worth doing before then.

### Next batch (2026-10-23)

Ordered by expected gain per GPU hour on the current engine. Each is one `bench/spec_depth_bench.py` or
`llama-bench` run with the production flags plus one change, compared with a reference arm **in the same
session** (cross-session spread reaches ~6%: [results](../results/20261024-engine-b11846-240k/README.md)).

| ID | Change | Why now | Gate |
|---|---|---|---|
| E5 | Upstream rebase when PR #30792 merges | Drop the local patch if upstream covers `q5_1` V | 240K pair per [sop/update-engine.md](sop/update-engine.md) |

Done in this batch: MTP n=4 re-check, n=3 stays ([results](../results/20261023-mtp-n4-240k-pr30792q51/README.md));
E2 KV `q8_0`/`q8_0` at 245,760: no faster than `q8_0`/`q5_1` on a same-session rerun, +591 MiB VRAM and 16K
less context; a quality-only ≤240K alternative, not adopted ([results](../results/20261024-kv-q8q8-240k-pr30792q51/README.md)); E3 empty context:
MTP n=3 76.3 tok/s, spec off 39.1 ([results](../results/20261024-probe-ab-262k-pr30792q51/README.md)); engine rebased to
b11846, neutral, adopted ([results](../results/20261024-engine-b11846-240k/README.md)); E4 probabilistic drafts at
240K, temperature 1: code +9.9%, copy -10.3%, essay +0.2%, undecided with 3 samples, not adopted; next is the
T24 session replay ([results](../results/20261024-e4-mtp-prob-240k/README.md)).

## Coding suite design (B1a, 2026-10-18)

**Status:** implemented (B1b: [`bench/coding_suite.py`](../bench/coding_suite.py), usage in
[`bench/README.md`](../bench/README.md)); run once, seed 1 on the 27B
([results](../results/20261018-coding-suite-baseline-27b/README.md)). The gate policy is in
[DECISIONS.md](DECISIONS.md) (2026-10-18).

Each task is a pinned release of a pure-Python repository whose own tests run on stdlib `unittest` with no install
step. A stored small mutation injects a bug (CS6 instead asks for a new error message); the model fixes it with three
tools in a throwaway `git worktree`. Injected bugs are new code, so the fix is not in any training set; replaying real
upstream fixes was rejected because those fixes are public and older than the models.

| ID | Category | Repo @ commit (tag) | Injected change | Test command | Timeout |
|---|---|---|---|---|---|
| CS1 | local bug fix | [hukkin/tomli](https://github.com/hukkin/tomli) @ `a2a578949199336ebc3884eeba4aede87da41ef2` (2.5.0) | `_parser.py`: `\U` escapes read 4 hex digits instead of 8 | `PYTHONPATH=src python3 -m unittest -q` | 1,200 s |
| CS2 | cross-file change | [more-itertools](https://github.com/more-itertools/more-itertools) @ `4aeb4338ae1407d8da9723e86da99efeb446f719` (v11.2.1) | `iequals` removed from `more.py`, `more.pyi` and `docs/api.rst`; the prompt specifies it | `python3 -m unittest discover -s tests -q` + a hidden structural test (stub, docs, `__all__`) | 1,200 s |
| CS3 | tool-error recovery | [bottlepy/bottle](https://github.com/bottlepy/bottle) @ `b0a0a1014f7a7e6f6b7c193886a0913f46ee3ee6` (0.13.4) | `parse_range_header` off by one; the 1st `write_file` and the 1st `run_tests` return injected errors | `python3 -m unittest discover -s test -t . -q` | 1,200 s |
| CS4 | long-context dependency lookup | [Python-Markdown](https://github.com/Python-Markdown/markdown) @ `2258b48e551d0df7b149ea9c33969bea7c7a0a2b` (3.11.1) | `util.code_escape` stops escaping `&`; the symptom is reported for code spans and blocks | `python3 -m unittest discover -s tests -t . -q` | 3,600 s |
| CS5 | post-compaction continuation | bottle, same commit | `html_escape` stops escaping `'`; the only description is in a fixed compaction summary, then "Continue." | as CS3 | 1,200 s |
| CS6 | artifact omitted from a bounded tool result | tomli, same commit | none; a hidden test outside the worktree expects a new duplicate-table message, visible only in the full log that the truncated `run_tests` result points to | as CS1, then the hidden test | 1,200 s |

- **Tools**: `read_file`, `write_file`, `edit_file` (one exact, unique replacement), `run_tests` (the visible command,
  last 4,000 characters; CS6 shows 3 lines). `edit_file` came in suite version 2 (B1c, 2026-10-18): with whole-file
  writes only, CS2 (`more.py`, ~4,900 lines) and CS3 (`bottle.py`, ~4,500 lines) hit `max_tokens` while rewriting
  the file (5/5 episodes `length`), a limit failure, not a quality one. CS3's injected write error hits the first
  write of either kind.
  Limits: 40 assistant turns, `max_tokens` 32768. Harness wiring is out of scope; the runner is its own client of
  `/v1/chat/completions` with streaming tool calls, attached to the engine already serving `:8080`.
- **Scoring**: restore the test folder from the pinned commit (edited tests cannot pass), add hidden tests, run the
  command on the final worktree, always. Two columns: `tests` (exit 0, the quality outcome) and `completed` (final
  message inside the timeout and turn limit); pass = both. Speed A/Bs compare the columns separately.
- **Sampling**: the alias's `models.toml` sampling table sent per request (27B: temperature 1.0, top_p 0.95, top_k
  20, min_p 0.0), seed 1 by default, one fresh worktree per task and seed. The run records any control the server
  ignores.
- **Regression rule** (screening, not proof of equivalence; seed-1 default since 2026-10-18, to keep an engine update
  to one ~1 h run): per task against the baseline arm, a seed-1 loss (baseline passes, candidate fails) reruns that
  task with seeds 2-3 on both arms; on seeds 1-3 a `tests` drop of 2 or more is a regression, a drop of 1 reruns seeds
  4-6 on both arms, where a drop of 2 or more of 6 is a regression. Any regression rejects the arm.
- **CS4 depth**: real files, `util.py` first so the cause is at the earliest position and farthest from the symptom,
  then the rest of the package, tests and docs, until the initial request would pass 120,000 tokens (Qwen3.8-27B
  tokenizer). The file list is then frozen, so every model gets the same bytes and reports its own token count. 128K
  sits in the middle of real sessions, which compact at ~157-183K and resume at 46K-67K
  ([agent-traffic.md](measurements/agent-traffic.md)). A frozen **CS4-deep** variant (180,000 tokens) runs only
  for A/Bs that target depth and is reported outside the standard score. The depth benches already cover 240K.

**Fixture check** (Python 3.14.8, no model): each commit resolved from its release tag in a fresh clone; for all six
tasks the visible tests exit 0 on the pinned commit, exit 1 with the bug and exit 0 with the reference fix. Baseline
suites: tomli 18 tests, more-itertools 930, Python-Markdown 1,126, bottle 377 (needs `-t .`), each under 10 s.

**Rejected**: [tool-eval-bench](SOURCES.md#awesome-local-ai-catalog-2026-10-10) (mock tools only, four
third-party packages); kjd/idna (its suite needs `hypothesis`); a 190K or 240K default depth, and 150K (too close to a
60% compaction threshold).

**Limits and open items**: one seed per task catches only large regressions and a task the baseline fails gives no
signal; flakiness and the ceiling risk were not measured (B1c cut); the 120,000-token cutoff is measured in B1b;
whether Strata honours `seed` is unverified; CS5
uses a fixed summary, so it tests continuation, not the harness's compaction quality.

## llama.cpp PR #29509 local trial (2026-10-04)

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#llamacpp-pr-29509-local-trial-2026-10-04).

## Executable optimization queue review (2026-10-03, not run)

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#executable-optimization-queue-review-2026-10-03-not-run). T25, T29 and the adoption rules stay open below.

### Queue reconciliation and priority

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#queue-reconciliation-and-priority).

### P0: make the measurements answer the intended question

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#p0-make-the-measurements-answer-the-intended-question).

### P0: one prefix trace, then a conditional checkpoint experiment

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#p0-one-prefix-trace-then-a-conditional-checkpoint-experiment).

### New T25: reduce tool-output growth before it enters history

**Hypothesis, not measured:** focused tool responses plus recoverable artifacts can reduce new
prefill tokens and later attention work without invalidating an already cached prefix. This is
not another base-system-prompt trim, nor retrospective `shake` rewriting.

First rank tool categories by their actual newly appended tokens on the frozen coding suite.
If output shaping already eliminates large responses, close this item. Otherwise compare unchanged
behavior with bounded excerpts at emission for the largest category only: preserve errors, paths,
line references and an accessible complete artifact; never silently discard information.
Replay must include a later question needing omitted details, so the agent has to retrieve them.
Record tool-input tokens, artifact re-reads, failures, cache reuse, compactions and task wall time.
Proposed gate: ≥10% lower paired median task wall time, unchanged task success and no missing
evidence; reject if extra reads/retries erase the gain. Implement at the existing tool/harness
response boundary only after this A/B, not as a new middleware service.

### New T26: preserve request locality without adding slots

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#new-t26-preserve-request-locality-without-adding-slots).

### New T27: profile the MTP verification path before porting kernels

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#new-t27-profile-the-mtp-verification-path-before-porting-kernels).

### New T29: native quantized-KV multi-query verify kernel (2026-10-18, not started)

**Why.** T27's attribution already answered "is attention dominant": FA is ~55% of a 240K MTP step
([results](../results/20261003-fa-attribution-qwen38-shape/README.md)). llama.cpp master still sends
our 4-token verify with `q8_0`/`q5_1` KV to TILE, which first converts the whole K/V view to f16;
that path costs 4,574 µs per op at 240K vs. 2,559 µs with f16 KV, and moves only ~10% of nominal
bandwidth. Widening the VEC gate is not the shortcut (#29935: -19 to -22% at batch 4). Evidence and
references: [SOURCES.md](SOURCES.md#tinygrad-qwen38-fork-verify-kernel-references-and-turboquant-kv-2026-10-18).

**Design to port, not code to import.** The tinygrad-qwen38 fork's `AMD_ATTN_MQ` path is the
closest working gfx1100 reference for our exact shape (D 256, GQA up to 8, up to 8 query tokens):

1. One work-group per (KV head, 256-position chunk); all `n_tokens x 6` query rows of that KV head
   share each 16-position KV tile, so K/V are read once per verify step, natively quantized.
2. QK with `v_wmma_i32_16x16x16_iu8`: Q quantized to int8 per row (llama.cpp VEC already uses a
   `q8_1` Q for quantized K), `q8_0` K used as stored, the per-32 K scale applied per pair of WMMA
   steps. PV with `v_wmma_f32_16x16x16_f16` after dequantizing `q5_1` V into LDS.
3. Split-K partials (m, l, unnormalized O) per chunk, then one merge kernel (flash decoding).
   Cross-check the merge against vLLM's Triton unified attention split-K and Vulkan #30190.

Skip the fork's KV format (4-bit codebook + QJL): it changes quality, which this trial must not.

**Steps and gates.**

1. Re-run the T27 `test-backend-ops` perf case on the adopted b11718 `hip-kvmix` build to confirm
   the dispatch and the 240K numbers did not move.
2. Write the kernel in `ggml/src/ggml-cuda/` as a new FA path gated to HIP RDNA3, D 256, quantized
   `q8_0`/`q5_1`, `3 <= ne[1] <= 8`; every other shape unchanged. Keep it a local patch on the
   pinned build, recorded in [`ENGINES.md`](ENGINES.md).
3. Op level: `test-backend-ops` FLASH_ATTN_EXT correctness for the new cases (NMSE within the
   existing TILE tolerance), then µs per op at 32K/131K/196K/240K and nb 3/4. First bar: at or below
   the f16 TILE time (2,559 µs at 240K, ~+30% decode upper bound); a bandwidth-bound kernel would go
   further (~0.6 ms per op for ~445 MiB at ~770 GB/s; calculated, not a forecast).
4. End to end: the T27 gate (≥8% mean decode at 190K and 240K beyond repeat variation, no >2%
   empty-context regression, memory headroom), plus KLD vs. the current build because int8 Q changes
   numerics, plus the retrieval/coding gate. Any fault or NaN stops the trial.

Precondition: Qwen3.8-27B tuning is paused until Qwen4 ships ([DECISIONS.md](DECISIONS.md)); the
kernel is shape-specific (D 256, GQA 6), so recheck Qwen4's attention shape before starting.

#### Cheaper route via llama.cpp PR #30792 (2026-10-22)

Try this before writing the kernel above. Source, read 2026-10-22 (PR text, diff and comments):
[#30792](https://github.com/ggml-org/llama.cpp/pull/30792) "CUDA: native q8_0 KV (and f16 K / q8_0 V) in the
flash-attn tile kernel" is **open and not merged** (updated 2026-10-22; one reviewer question about overlap with
#30202, no approval).

- **What it does.** TILE loads `q8_0` K/V blocks raw and dequantizes them to `half2` in registers during the
  global-to-shared copy (`flash_attn_tile_load_tile_q8_0`); the shared layout is the f16 one, so the math is
  unchanged, and `ggml_cuda_flash_attn_ext_get_alloc_size()` stops requesting the f16 scratch. That scratch
  conversion is the cost T29 measured. The selector keeps VEC for `ne[1] <= 2` unless the types are native and
  `gqa_opt_applies`.
- **Why it does nothing for us as is.** Native means K and V both `q8_0`, or f16 K with `q8_0` V (K also needs
  `ne[0] % 64 == 0`). The adopted pair is K `q8_0` with V `q5_1`, so it still stages both as f16. The native
  decision is by type only, so every `ne[1]` that reaches TILE takes it, prefill included; a commenter measured
  -77.5% prefill on gemma-4 26B-A4B (256/512-head attention) with native V in prefill, and none when native V was
  limited to decode.
- **Author numbers (not ours).** gfx1151 (RDNA3.5 iGPU), a 35B-A3B MoE at Q4_K_M, no MTP: tg +19.0% at 16K
  and +61.9% at 63K with `q8_0`/`q8_0`, f16 control within ±0.2%, `test-backend-ops -o FLASH_ATTN_EXT`
  3998/3998. Nothing is measured on gfx1100, the 27B, 240K or MTP verify.

Extension, a local patch on b11820 (written and op-level validated 2026-10-22,
[results](../results/20261022-fa-native-q8q51-tile-op-level/README.md)):

1. A `q5_1` V loader (same register dequantization to the shared f16 layout) and a native rule for K `q8_0`
   + V `q5_1`, mirrored in `get_alloc_size()` (the PR's own comment requires both places to agree).
2. An `ne[1] <= 8` guard on the native decision in both places: MTP verify (3-4 tokens) takes the native
   loader, larger batches keep the f16-staged path.
3. Gates are T29's steps 1, 3 and 4: dispatch re-check, `FLASH_ATTN_EXT` cases for K `q8_0` / V `q5_1` at
   `ne[1]` 3, 4 and 9 (the last must not change), µs per op at 240K against 4,574 µs now and 2,559 µs for f16 KV,
   then the end-to-end gate. Hypothesis to check by parity: the loader yields the same f16 values as the
   current staging, so KLD should not move; still measure it.

**Op-level outcome (2026-10-22).** Steps 1-3 done: 30/30 `FLASH_ATTN_EXT` cases OK (n_q 1-4, 8, 9, 64), and at
240K the verify op (n_q 4) drops from 4,550 to 3,244 µs (-29%), n_q 1 from 3,986 to 1,625 µs (-59%), f16
control unchanged. 3,244 µs misses the f16 TILE bar (2,559 µs), so the gain ceiling is ~15% end-to-end at
240K (calculated). Next: the end-to-end 240K A/B against plain b11820; the full kernel above only if a
measured gap remains worth it.

### Adoption and rollback

Freeze at least six executable coding tasks before quality-affecting A/Bs: a local bug fix,
cross-file change, tool-error recovery, long-context dependency lookup, post-compaction continuation
and retrieval of an artifact omitted from a bounded tool result. Pin repository commits, prompts,
test commands, tool/harness versions and seeds. Use isolated worktrees and independent task
outcomes; an identical synthetic prompt repeated three times is not three quality samples.

After a candidate passes, repeat a real long agent session, including restart/recovery and the
actual streaming tool-call API. Keep retrieval, KLD and coding scores separate. Preserve failing
runs and publish commands/effective settings per [`BENCHMARK-FORMAT.md`](BENCHMARK-FORMAT.md).
Then update the single adopted profile, engine inventory if needed, STATUS and DECISIONS together.
Retain the prior pinned binary/config outside the active manifest for rollback; restore it on a
quality, reliability or memory regression, and re-run `check-sync.py` and real inference smoke.
No adoption, GPU inference or performance improvement is claimed by this review.

### Status after the 2026-10-03 test session (annotations to this review)

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#status-after-the-2026-10-03-test-session-annotations-to-this-review).

## End-to-end quality and reliability before tuning (2026-10-02, proposed; not run)

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#end-to-end-quality-and-reliability-before-tuning-2026-10-02-proposed-not-run).

## Hypothesis review (2026-10-03, no runs)

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#hypothesis-review-2026-10-03-no-runs).

## Fork vs. wait for upstream, and the rdna-boosts GQA-6 FA band (2026-10-01, candidate, not run)

Archived: [archive/engines-experiments-2026.md](archive/engines-experiments-2026.md#fork-vs-wait-for-upstream-and-the-rdna-boosts-gqa-6-fa-band-2026-10-01-candidate-not-run).

## KVMem trial round 2 and final round (2026-09-30, not adopted)

**Outcome: candidate = budget 28,672 + `--kvmem-block-tokens 32`; meets 3 of 4 go/no-go criteria, agent run (T6) outstanding, not adopted.** Moved to [`measurements/kvmem.md`](measurements/kvmem.md#kvmem-trial-round-2-and-final-round-2026-09-30-not-adopted).

## KVMem trial (round 1 run 2026-09-30, not adopted)

Round 1: tg 40-49 tok/s at 244K vs. 20.8 baseline; budget 49,152 crashed. Moved to [`measurements/kvmem.md`](measurements/kvmem.md#kvmem-trial-round-1-run-2026-09-30-not-adopted).

## Candidates from third-party repositories (2026-10-02, not run)

Source rows and verdicts: [`SOURCES.md`](SOURCES.md#third-party-tuning-repositories-reviewed-2026-10-02).
Nothing here is adopted.

| Candidate | Variable | Why it might matter | Kill criterion |
|---|---|---|---|
| `GGML_CUDA_GRAPH_OPT=1` (env var, exists in b11160, off by default) | Environment only, same binary and flags | Enables graph optimization with concurrent streams when HIP graphs are in use; reported +1.4% tg, +1.0% pp at empty context without MTP (dense model) | Under ~2% tg at 190K/240K with MTP n=3, or any output change at greedy, or a VRAM increase |
| `--spec-type draft-mtp,ngram-map-k` on a replayed multi-turn session | Spec type only | A turboquant-fork build reported -17.4% session wall time that a single-request benchmark cannot see; folds into the prepared n-gram A/B in [`speculative.md`](measurements/speculative.md#n-gram-stacked-on-mtp-how-llamacpp-combines-them-source-reading-2026-09-29) | No wall-time gain across turns, or runaway repetition |
| `-DGGML_LTO=ON` build | Build flag only | Asserted "+5-15%" with an empty A/B table; low prior because decode is memory-bound | Under ~2% tg or pp, or a longer build for no gain. **Killed 2026-10-06**: within ±0.6%, HIP library byte-identical ([results](../results/20261006-t12-lto-b11454/README.md)) |
| `GGML_CUDA_DISABLE_GRAPHS=1` | Environment only | Diagnostic for a HIP-graph exec-update hang reported by a third party; not a speed candidate | Run only if a hang appears; never proactively |
| cafe-llama.cpp fork build (`a0d43f3`, upstream base `f1cee99`), single-backend HIP | Engine build; then `--spec-draft-n-max` 3/4/6 | Hybrid-GDN trunk fusions (`src/models/qwen35.cpp`) may cut the target pass at depth; the author claims cheaper MTP on an RTX 3090, but no draft-cost change for Qwen3.8 was found in the code ([`SOURCES.md`](SOURCES.md#cafe-llamacpp-fork-and-the-quimedesu-x-thread-2026-10-02)); never run on AMD | Under ~5% tg at 190K/240K vs. b11160 `hip-kvmix` n=3, any output change at greedy, a build failure on gfx1100, or a missing `kvmix` FA-quants kernel (the fork is a 275-file diff, not a patch to maintain) |

Not carried here: `--reasoning-budget` (profile-level, see the [hypothesis review](archive/engines-experiments-2026.md#hypothesis-review-2026-10-03-no-runs)), undervolt (deferred GPU
care) and the fork-only `turbo4`/`turbo2` V caches (not in our engine).

## Candidates from the inference-optimisation skill (2026-11-20, not run)

Source rows and verdicts: [`SOURCES-community.md`](SOURCES-community.md#inference-optimisation-agent-skill-2026-11-20).
Nothing here is adopted; no run is planned yet.

| Candidate | Variable | Why it might matter | Kill criterion |
|---|---|---|---|
| Theoretical decode ceiling for the current profile (bytes read per token ÷ measured VRAM bandwidth, MTP acceptance applied), the skill's `references/ceilings.md` method | None: arithmetic plus one bandwidth measurement | Tells whether ~40 tok/s is near the card's limit or whether engine work still has room; lets a target be rejected before measuring | Not a speed change; done once a number with its inputs is recorded in the topic doc |
| Same-build decode-speed A/B of KV `q8_0/q5_1` vs. `f16` at a depth where `f16` fits | KV types only | The skill reports q8_0 KV 45.4 → 27.0 tok/s on a model with KV in 16 of 64 layers (backend not stated); Qwen3.8-27B is also hybrid. First check whether an existing result already answers it | `q8_0/q5_1` within ~3% of `f16`; KV policy stays unchanged either way unless the gap is large, which would need a [`DECISIONS.md`](DECISIONS.md) row |

## Candidates from the RDNA-FAST fork (2026-11-06, not run)

Source: [RDNA-FAST](https://github.com/serrynaimo/RDNA-FAST) at `2ec3411` (2026-11-06), a llama.cpp fork on
ROCmFPX tuned for agents on an RX 7900 XT 20 GB, Windows 11, ROCm 10.1, Swift 1.5 IQ4_XS at 96K, `q4_0` KV,
`-np 2`, `-ub 2048`. Claims and their evidence status:
[SOURCES-community.md](SOURCES-community.md#rdna-fast-fork-2026-11-06). Its README states that nothing was measured
on an XTX, it documents no Linux HIP build and names no upstream base, and most speed rows compare against LM
Studio, not stock llama.cpp. Treat every number as a hypothesis for our profile.

**Comparison rule.** The fork lacks our PR #30792 `q5_1` V TILE path, so fork vs. `hip-kvmix` mixes two
changes. Measure each candidate as fork-with vs. fork-without (its env switch or flag) at our flags, and port a
winner to `hip-kvmix` only after that.

| ID | Candidate | Why it might matter here | Route | Kill criterion |
|---|---|---|---|---|
| R1 | Hermes reasoning echo | The fork measured a median 5K-token re-prefill per exchange when the client (Hermes) drops past thinking. Our server reuses the prefix only when `reasoning_content` comes back ([agent-traffic.md](measurements/agent-traffic.md#multi-turn-prefix-reuse-with-reasoning-2026-10-03)); omp sends it, Hermes is unchecked | No GPU run: `scripts/cache_misses.py` on a log with Hermes traffic. If it re-prefills, fix the client first; a server-side equivalent of `--reasoning-preserve` second | Hermes requests show full reuse across user turns. **2026-11-06: deprioritized**, no sign in four logs and Hermes' source sends `reasoning_content` back for our provider; on-wire check still open ([agent-traffic.md](measurements/agent-traffic.md#sessions-of-2026-11-0506-host-cache-thrash-and-the-lost-shared-prefix-four-logs)) |
| R2 | Keep the oldest checkpoint on eviction | The first request after each compaction reused 0 of ~13.9K shared tokens because `--ctx-checkpoints 4` evicts the oldest checkpoint first ([agent-traffic.md](measurements/agent-traffic.md#remaining-miss-classes-after-the-compaction-change-2026-10-04-single-session)); the fork keeps the checkpoint at the first user message and evicts the one leaving the smallest gap. Compacting at ~35% makes this case more frequent. **Measured 2026-11-06**: 18 such re-prefills in four logs, 984,474 tokens and 1,575 s, of which 503,809 tokens were the shared prefix ([agent-traffic.md](measurements/agent-traffic.md#sessions-of-2026-11-0506-host-cache-thrash-and-the-lost-shared-prefix-four-logs)) | Flag first: `--ctx-checkpoints 10` keeps the ~28K checkpoint through a 28K-92K cycle (about eight checkpoints ~8K apart, 149.6 MiB each in host RAM and inside every `--cache-ram` entry). Patch second: v0.9.0 evicts `checkpoints.front()` (`tools/server/server-context.cpp:2748`), so keep the front one; upstream [#22826](https://github.com/ggml-org/llama.cpp/pull/22826) (evict the most redundant checkpoint) closed unmerged | No `erasing old context checkpoint (pos_min = 28...)` line in the next session and the post-compaction prefill shrinks by ~28K tokens; kill if it does not, or if R8 cannot absorb the larger cache entries. **2026-11-06: flag variant adopted** (`--ctx-checkpoints 10`, no patch): replay post-compaction prefill 48,030 → 20,025 tokens, no `pos_min = 28004` erase ([results](../results/20261106-ctx-checkpoints-replay/README.md)) |
| R3 | SSD prompt cache (`--cache-disk`) | Hybrid model: a lost slot re-prefills from scratch. Host RAM (`--cache-ram 12288`) survives a side request but not a restart, an alias switch (`launch.py`) or two long conversations taking turns (1,094 s of LRU re-prefill in one session: [agent-traffic.md](measurements/agent-traffic.md#sessions-of-2026-11-0506-host-cache-thrash-and-the-lost-shared-prefix-four-logs)). The fork: 30-50 s to ~4 s after a restart, 77-105 s to 2.9 s back to a 40-53K conversation | Wait: upstream [#28092](https://github.com/ggml-org/llama.cpp/pull/28092) (`--cache-disk`, open) will be replaced by a maintainer's version ([comment](https://github.com/ggml-org/llama.cpp/pull/28092#issuecomment-5515802845), 2026-09-02) and saves GPU state straight into a `MAP_SHARED` file mapping, reported to livelock on ROCm and on RDNA3 Vulkan ([comment](https://github.com/ggml-org/llama.cpp/pull/28092#issuecomment-5629774117)); R8 covers the thrash meanwhile; [#20819](https://github.com/ggml-org/llama.cpp/pull/20819) (checkpoints across slot save/restore, open) is related | Restore of a ~180K state not under ~15 s from our NVMe, or any output change at greedy after a restore |
| R4 | Reduced MTP draft vocabulary (`ROCMFPX_DRAFT_VOCAB=24576`) | The draft head scores 24,576 candidates instead of 248,320; the main model still verifies against the full vocabulary. Fork: decode +9% short, +3-5% at 41K | Low priority: upstream [#31031](https://github.com/ggml-org/llama.cpp/pull/31031) (`--spec-draft-vocab`, open); on an RX 7900 XTX (Vulkan) +9% at n-max 3 on a short prompt but 64.4 to 63.9 tok/s at 62K ([comment](https://github.com/ggml-org/llama.cpp/pull/31031#issuecomment-6673254624), 2026-11-06), so little is expected at 240K | Under ~3% tg at 240K with MTP n=3, or lower acceptance with no net gain |
| R5 | Rollback by replay (`ROCMFPX_RS_REPLAY`) plus lean MTP reserve (`ROCMFPX_MTP_LEAN_RESERVE`) | VRAM, not speed: the MTP draft context reserves 80 instead of 784 MiB, and replay drops the recurrent-state copy per drafted token. Freed VRAM could fund V `q8_0` at 262K (estimate ~1.34 GB more, not measured) or a larger `-ub` | Fork build, env switches on/off, peak VRAM at 262K | Under ~0.5 GB peak VRAM saved at 262K, or tg down more than 1% |
| R6 | Hybrid-model kernel fusions (`GGML_HIP_GDN_CONV_SNAP`, `GGML_HIP_MMVQ_FUSE_VERIFY`) | Fork: decode +2.3-3.9% together. Upstream #31660 (MTP conv snapshots) merged after v0.9.0 ([ENGINES.md](ENGINES.md)) | Next engine update past v0.9.0: it also brings reference-counted checkpoints (#30137, merged 2026-11-05, 31 commits after the tag), which cut the RAM cost of R2's extra checkpoints in `--cache-ram` entries; fork switches only if upstream lacks the fusion | Under ~2% tg at 240K |
| R8 | `--cache-ram` size (no fork) | **Downgraded 2026-11-06**: the large LRU re-prefills in the logs look like cold new conversations, not evictions ([agent-traffic.md](measurements/agent-traffic.md#sessions-of-2026-11-0506-host-cache-thrash-and-the-lost-shared-prefix-four-logs)). With compaction at ~35% the main state stays near 100K (~4.3 GiB at ~43.6 KiB/token), so the 12,288 MiB set for 180K states may be lowered once host RSS is logged | Profile flag only, after the RSS sidecar (R0b) | Any LRU re-prefill of a returning conversation, or no RSS saving |
| R9 | `-np 2` without `--kv-unified` (2 x 131,072) | Would keep two alternating conversations resident in VRAM with no host cache; v0.9.0 splits `n_ctx` per slot when not unified and errors (no shift) past it | **Blocked**: MTP draft acceptance collapses to 0 with `-np` > 1 on `qwen35` ([#27572](https://github.com/ggml-org/llama.cpp/issues/27572), closed not planned; fix [#27705](https://github.com/ggml-org/llama.cpp/pull/27705) open), plus ~449 MiB more recurrent state against ~190 MiB of free VRAM at peak | Revisit when #27705 or an equivalent merges |
| R7 | n-gram probe ramp and shadow probes | Our `ngram-map-k4v` costs -0-2% on tasks that do not copy ([results](../results/20261003-ngram-mtp-stacking/README.md)); the ramp gates long drafts behind six accepted probes | Fork build, `--no-spec-ngram-map-ramp` as the reference arm | No gain on essay/code at 240K, or copy below the adopted 54.7 tok/s at 240K |

Order (revised 2026-11-06, sweet spot of speed, quality and host RAM):
1. **R0b, measure first (no profile change):** add host RSS of `llama-server` to the `launch.py` sidecar CSV, and teach `scripts/cache_misses.py` to label compactions at ~35% (new prompt ~0.5-0.65 of the old one, `f_keep` ~0.3) and to count "shared prefix lost" requests (LCP of 20K or more with a full re-prefill).
2. **R2 as a flag:** `--ctx-checkpoints 10`, `--cache-ram` unchanged, so host RAM stays bounded by the cache cap plus ~0.9 GiB of extra active-slot checkpoints. Gate: shared-prefix-lost requests near 0, peak RSS within budget, tok/s unchanged.
3. **Engine update past #30137** with the `q5_1` patch: reference-counted checkpoints and MTP conv snapshots (R6); 240K pair for speed, the coding suite for quality, RSS for RAM.
4. **R8 downward** if RSS shows headroom is unused (frees host RAM); **R2's patch** (keep the front checkpoint at `--ctx-checkpoints 4`) if step 2 costs too much RAM.
5. Waiting: R3 (maintainer's disk cache), R9 (MTP multi-slot fix), R4 (no gain at depth), R1 (on-wire check only).
of the fork for gfx1100 with `-DGGML_CUDA_FA_ALL_QUANTS=ON` that loads our model at `-ctk q8_0 -ctv q5_1` and
passes `scripts/smoke.py`. Kill R0 on a build failure or a missing `q8_0`/`q5_1` FlashAttention kernel.

Not carried: the WMMA GEMM prefill (it needs `-ub` 512 or more, while 262K runs at 256 to save VRAM and 1024/2048
gained nothing at depth: [TRIED.md](TRIED.md); the fork's stock-quant gain is small, 39-48 to 45-48 TFLOPS), the
GQA-6 FlashAttention band (needs K and V of one type: [TRIED.md](TRIED.md)), `q4_0` KV (quality), `-np 2` with
slot ranges, the shared pass or request priority (one slot wins here), DFlash2 (mostly lost at 190K and 240K), the decision
classifier, and MoE expert handoff (experts still live in host RAM, the limit that paused Strata).

## Harness-adapter LoRA for Qwen3.8-27B (2026-11-17, candidate, not run)

[`harness-hub/Qwen3.8-27B-pi-adapted`](https://huggingface.co/harness-hub/Qwen3.8-27B-pi-adapted) is a rank-32
LoRA (GGUF F16, ~319 MB, in `harness-hub/Qwen3.8-27B-pi-GGUF`) trained with RL inside the pi harness. Claims
and evidence status: [SOURCES-upstream.md](SOURCES-upstream.md#agent-harness--api-compatibility-context-only).

Why it does not transfer directly to our profile:

- **Thinking.** Trained and evaluated with thinking off; our profile runs `--reasoning-effort medium`. No
  per-effort numbers are published (a "better at every reasoning level" claim in the announcement has no
  table; the release blog returned HTTP 401 on 2026-11-17).
- **Base quant.** Trained on BF16; the card recommends Q8_0 and says the GGUF version was not re-evaluated.
  Ours is GSQ-RCO `IQ3_S`.
- **Harness.** Trained on vanilla pi (stock prompt and tools, 50 steps, 65K-token rollouts, tool-efficiency
  reward). Our harness sends a ~33K-token prompt with 44 tools
  ([agent-traffic.md](measurements/agent-traffic.md#gentle-shell-base-prompt-2026-11-17-single-capture)).
- **MTP.** `common/speculative.cpp` has no LoRA handling (source read, 2026-11-17), so the MTP head likely
  drafts unadapted: acceptance may drop. That the server applies the adapter only to the target context
  is unverified.

**Mechanics (source read, llama.cpp master, 2026-11-17).** `--lora` adds `B·A·x` in the graph next to the
unchanged quantized matmul, so it runs on the `IQ3_S` base without a merge; `llama-export-lora` would
re-emit adapted tensors as F16, losing the IQ3_S size. `--lora-init-without-apply` plus `POST
/lora-adapters` toggles it without a restart.

**Proposed A/B** (coding suite, same IQ3_S-mtp GGUF, adopted flags): (A) current profile, (B) `--lora`
with thinking off, (C) base with thinking off, (D) `--lora` with thinking medium. Record pass rate, tool
calls, wall time, tok/s, MTP acceptance and peak VRAM. Kill criterion: B and D both below A on pass rate,
or the adapter fails to load (tensor-name mismatch on the DeltaNet layers aborts at load). Wait for the
release blog first if it publishes per-effort results.

**Community quants (2026-11-20, scout, not re-checked; no independent task evaluation exists).** In the
11-13.5 GB band: netprojects `Q3_K_M` 13.5 GB and `IQ3_XXS` 11.4 GB with the MTP layer kept at Q4_K (KLD vs.
their Q8_0: 0.0804 and 0.1244, far above GSQ-RCO `IQ3_S`); mradermacher i1 `IQ3_S` 12.9 GB (MTP not confirmed);
IsValorum NanoPlus 11.5 GiB with `blk.64.nextn.*` present. [#32123](https://github.com/ggml-org/llama.cpp/issues/32123)
runs `--lora` together with `--spec-type draft-mtp` on Qwen3.8-27B (its bug is slot-cache invalidation on adapter
switch). netprojects states the adapter changes only attention q/k/v/o in the 16 full-attention layers and
gate/up/down in all 64 layers; the MTP layer is untouched. Its card quotes SWE-bench Pro 29.4% -> 62.7%, not the
39.2% -> 64.7% above: re-check the adapter card before the A/B. The runtime `--lora` arm on our base stays the
cheapest test.

## Engine alternatives review (2026-11-22, desk review, nothing built)

Question put by the user: does maintaining our own llama.cpp `kvmix` build still make sense, or is
there a published engine, fork or route that is better, simpler or faster? Read-only review of the
alternatives recorded in [`SOURCES-community.md`](SOURCES-community.md) and the repositories below;
no new build, no measurement. The measured baseline it is judged against is the adopted engine:
`hip-kvmix` at 240K, 33.2 / 54.7 / 22.5 tok/s essay/copy/code ([STATUS](STATUS.md)).

| Route | What it offers | Why it does not replace `hip-kvmix` here | Status |
|---|---|---|---|
| Prebuilt llama.cpp binaries (ggml-org release assets, [Unsloth](https://github.com/unslothai/llama.cpp), Lemonade, Arch AUR `llama.cpp-hip`) | No build step at all | None ships the native K `q8_0` + V `q5_1` FlashAttention TILE path: the AUR package enables `FA_ALL_QUANTS` but its base (b10705) predates PR #30792, so a quantized V is converted to `f16` there, and the ggml-org/Unsloth/Lemonade builds have neither that path nor a current base. That pair is worth +18-27% decode at 240K measured ([D1](../results/20261023-d1-pr30792q51-240k/README.md)) and is the whole reason the own build exists | Rejected (no candidate has the kernel) |
| Upstream [#31234](https://github.com/ggml-org/llama.cpp/pull/31234) (native `q4_0`/`q8_0` KV in `flash_attn_tile`) | Would retire the patch | Still open; its quantized rows exist for gfx1201 only, so gfx1100 compiles empty instances (checked 2026-11-20) | Waiting |
| [GodGMN/llama.cpp](https://github.com/GodGMN/llama.cpp) `inkling-rdna3` | In-kernel relative-bias FA + fused HIP kernels; the only way to run Inkling-2-Mini at 262K here (42.0 tok/s) | Inkling only, and two of its changes (q8_1 input cache, graph fusion matchers) affect every model; not a base for the Qwen default | Built and measured 2026-11-22 ([results](../results/20261122-inkling-rdna3-fork/BUILD.md)) |
| [unslothai/llama.cpp PR #386](https://github.com/unslothai/llama.cpp/pull/386) (banded FA + 3 fused kernels) | Fixes quantized KV on Inkling (8-bit KV otherwise used *more* VRAM than f16) | Fork-only and CUDA-benchmarked; not in b12633. Relevant only when the model returns | Not applicable yet |
| [phoenixhaxor/exllamav3-rocm](https://github.com/phoenixhaxor/exllamav3-rocm) (+ TabbyAPI) | EXL3 at 4.00 bpw measured at 71.6 tok/s after a 51K prompt by a third party on a 7900 XTX | Stale since 2026-09-26, with the RDNA3 work moved to [`SelfRef/exllamav3-rdna`](https://github.com/SelfRef/exllamav3-rdna); Q8 KV caps around 192-196K, so it cannot serve the single 262K provider; EXL3 leaves less VRAM headroom. The user's pointer, [issue #2](https://github.com/phoenixhaxor/exllamav3-rocm/issues/2), was not re-read for this review; the facts above are repository state | Not adopted (deprioritized 2026-09-26) |
| `ik_llama.cpp`, `mistral.rs` | Different quant/attention stack | Neither has gfx1100 validation; `ik_llama.cpp` documents unofficial ROCm support only | Not pursued |
| Strata `strata-engine` 0.1.65 | Pack-based engine, now with RDNA3 Flash-Next gains (prefill 1.44-2.10x, decode +17-22%) | A different runtime with its own packs and a RAM-bound install; kept as the optional second engine, not a llama.cpp replacement ([review](models/strata-qwen-flash-next.md#review-2026-11-22-v0218-and-v0219)) | Parked with Strata |

**Conclusion.** The own build still earns its place: one measured 18-27% decode gain at 240K comes
from a kernel pair that no prebuilt binary and no merged upstream PR provides, and the maintenance
cost measured on 2026-11-22 was one hand-rebased hunk across 523 upstream commits (v0.9.0 → b12633,
[results](../results/20261122-engine-b12633/README.md#patch-rebase)). What does *not* earn its place
is the manual part of the procedure: a versioned `build_engine` script is the next step (user
choice 2026-11-22, [DECISIONS](DECISIONS.md)), which removes the labour, not the need.

## Upstream watchlist (2026-09-29)

Upstream items to re-check at each engine update ([`sop/update-engine.md`](sop/update-engine.md)); the pinned build
is in [`ENGINES.md`](ENGINES.md). Dated per-update checks and the 2026-09-29 pin note moved to the
[archive](archive/engines-experiments-2026.md#upstream-watchlist-2026-09-29).

| Upstream item | State and relevance | Limit |
|---|---|---|
| [#27530](https://github.com/ggml-org/llama.cpp/pull/27530) | Merged; cleanup after failed K/V and recurrent/hybrid state restoration. A robustness candidate. | No measured Qwen throughput or quality gain established here. |
| [#29393](https://github.com/ggml-org/llama.cpp/pull/29393) | Merged 2026-09-25; RMS_NORM+SCALE fusion, with an author-reported 4.2–4.8% MTP prefill gain on two CUDA GPUs. | HIP benefit on gfx1100 is unmeasured; check at the next pinned engine update, not a promised gain or a reason to upgrade alone. |
| [#28003](https://github.com/ggml-org/llama.cpp/pull/28003) | Draft; gfx1100 single-token, no-MoE RDNA3 GEMV fast path; author reports Q4_K per-GEMV 68.91→62.58 µs and 32-token total 493.9→448.5 ms on a 7900 XTX. | Not measured on IQ3_S, MTP verification batches or this repository's server profile; no local validation. |
| [#27489](https://github.com/ggml-org/llama.cpp/pull/27489) | Open; single-sequence/single-CUDA-device compute-buffer sharing; author reports 1,042 MiB saved on RTX 4090. | CUDA-only evidence; no HIP proof or speed result. Memory-watch only, not an optimization recommendation. |
| [#26648](https://github.com/ggml-org/llama.cpp/issues/26648) | MTP sampler assertion at long context on HIP; closed per [`depth.md`](measurements/depth.md). Moved from STATUS 2026-10-02. | Re-check on the next update |
| [#26038](https://github.com/ggml-org/llama.cpp/issues/26038), [#27282](https://github.com/ggml-org/llama.cpp/issues/27282), [#28433](https://github.com/ggml-org/llama.cpp/issues/28433) | MTP compute and draft-context sizing on HIP; all three closed NOT_PLANNED without a fix (2026-10-09, 2026-11-12). Moved from STATUS 2026-10-02. | The 262K MTP profile works as measured; re-check behaviour on the next update |
| [halo-box/strix-llama.cpp#56](https://github.com/halo-box/strix-llama.cpp/pull/56) | RDNA3 IQ2/IQ3 MMVQ scale change ([`SOURCES.md`](SOURCES.md)). Moved from STATUS 2026-10-02. | Closed unmerged (checked 2026-11-20); drop at the next cleanup |
| [BuffedMod IQ3_S quant](https://huggingface.co/tooltd/Qwen3.8-27B-GSQ-RCO-BuffedMod-GGUF) | Same quant with an upcast `output.weight` ([`SOURCES.md`](SOURCES.md)). Moved from STATUS 2026-10-02. | Model, not engine; untested here |
| [inference-optimisation skill](https://github.com/sybil-solutions/inference-optimisation-skill) | Methodology reference, read at `fda968e` ([`SOURCES-community.md`](SOURCES-community.md#inference-optimisation-agent-skill-2026-11-20)); look for new AMD or llama.cpp levers and gotchas. | Third-party; its results are not on AMD or llama.cpp |
| [inference-optimization-playbook](https://github.com/alesha-pro/inference-optimization-playbook) | Living map of 115 tested speed ideas (MoE offload on 4x RTX 3090, Inkling 2 Mini resident on one), read at `53868e2` ([`SOURCES-community.md`](SOURCES-community.md#inference-optimization-playbook-2026-11-22)); consult its ledger by tags before a campaign, re-read its `CHANGELOG.md` at each engine update or new model. | CUDA-only numbers; mechanisms transfer, values do not |
| [#30792](https://github.com/ggml-org/llama.cpp/pull/30792) | Still open (checked 2026-11-20); retitled to native `q8_0` K/V in the FA tile kernel, so it does not cover our V `q5_1`. | Our local patch stays needed |
| [#31234](https://github.com/ggml-org/llama.cpp/pull/31234) | Open (checked 2026-11-20); native quantized KV rows exist for gfx1201 only, gfx1100 compiles empty instances. | No gain here until a gfx1100 row lands |
| [#32201](https://github.com/ggml-org/llama.cpp/pull/32201), [#32455](https://github.com/ggml-org/llama.cpp/pull/32455) | Draft: #32201 routes only with F16 K/V (source-checked 2026-11-20); W7800 (gfx1100), Qwen3.8-27B Q8_0, MTP verify step 0.642x master time at 131K, 0.898x at 32K, 1.002x at 2K. #32455 FA split for gfx11 (scout, not re-checked). | No gain with our `q8_0/q5_1` KV unless it gains quantized-KV routing |
| `v1.0.0` tag and b12597 (2026-11-20) | Upstream went to 1.0; [#32331](https://github.com/ggml-org/llama.cpp/pull/32331) renamed the FA kernel symbols, so the `q5_1` V patch needs a rebase. v1.0.0 release notes (scout, not re-checked): reference-counted context checkpoints (#30137), `--defrag-thold` removed (unused here), FP8 KV `f8_e4m3` (#28392), `--fit` counts skipped NextN layers (#31569), fixed HIP BLAS workspace (#31838); master README shows `--ctx-checkpoints` default 32 (we pass 10). | Rebase cost, not a gain; diff `--help` at the update |
| ROCm 10.2.0 (2026-11-18) | [Release notes](https://rocm.docs.amd.com/en/docs-10.2.0/about/release-notes.html): "Improved fp16 and bf16 NN GEMM performance on gfx1100". Validated kernel is 7.0 (this PC runs 7.3.4). | Candidate: rebuild the current engine on 10.2 and A/B prefill |
| [#31495](https://github.com/ggml-org/llama.cpp/issues/31495) | Open: `--spec-type draft-mtp` cuts HIP prefill 74-80% (Vulkan +1%), decode +30%; RX 7700 XT (gfx1101), Windows, Swift-1.5 Qwen3.8-27B GSQ-RCO IQ3_XXS-mtp, b843e7dc and b11960 (issue body read 2026-11-20). Not in our measurements. | Measure prefill with and without `--spec-type` on the current build |
| [#31761](https://github.com/ggml-org/llama.cpp/pull/31761), [#31751](https://github.com/ggml-org/llama.cpp/pull/31751), [#31746](https://github.com/ggml-org/llama.cpp/pull/31746) | Drafts, W7800 (gfx1100), ROCm 10.1, Qwen3.8-27B Q8_0 (bodies read 2026-11-20): #31761 D256 FA staging +13.51% non-speculative decode at 131K; #31751 removes `J=32` MMQ register spills for 11 types incl. IQ3_S (only Q8_0 timed); #31746 D256 MMA FA tuning, F16 K/V. | KV-type coverage of #31761 unknown; #31751 is the one that touches our IQ3_S |
| [unslothai/llama.cpp PR #386](https://github.com/unslothai/llama.cpp/pull/386) | Banded FlashAttention + fused kernels for a quantized KV cache on Inkling-2-Mini (the kernel otherwise ignored 8-bit KV, which then cost more VRAM than `f16`); CUDA-benchmarked, fork only (read 2026-11-22). | Watch for an upstream proposal; it is the fix any quantized-KV Inkling run needs |
| GodGMN `inkling-rdna3` kernels | In-kernel relative bias (`INK_REL_BIAS`, `INK_FA_REL_BIAS`) plus fused clip/situ/conv/mix kernels on `b12600`, gfx1100-tested by its author; measured here at 262K ([results](../results/20261122-inkling-rdna3-fork/BUILD.md)). No upstream PR found on 2026-11-22. | If it is proposed upstream, re-check Inkling and the dense-mask compute buffer |
| `inkling2_loop` support upstream | [#32694](https://github.com/ggml-org/llama.cpp/pull/32694) merged 2026-11-20 (b12591) and [#32704](https://github.com/ggml-org/llama.cpp/pull/32704) (loop-slot re-share after the scale pass) merged 2026-11-21, both in b12633; the 48-block `inkling2` layout with scale tensors still needs a fork. | Model support is settled for `inkling2_loop` files; nothing to do until a model returns |
| [thefahien/elpis-on-7900xtx](https://github.com/thefahien/elpis-on-7900xtx) | Reference recipe: Qwen3.8-27B EXL3 4.00 bpw + DFlash2 on exllamav3-rocm, 7900 XTX; 71.6 tok/s decode after a 51,491-token prompt, max 131,072 context with Q8 KV, "192k context does not fit" (scout, not re-checked). | Not usable for the 262K provider |
