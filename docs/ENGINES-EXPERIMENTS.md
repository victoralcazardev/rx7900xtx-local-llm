# Engine experiments and watchlist

Live plan, open trials and upstream items being monitored. Nothing here is adopted; the builds actually in
use, with pinned versions and SHA256, are in [`ENGINES.md`](ENGINES.md), and tried-and-not-adopted results are
in [`TRIED.md`](TRIED.md). Proposed experiments below are not local results unless explicitly marked as run.
Finished, superseded or rejected write-ups (PR #29509 trial, the 2026-10-03 queue, the quality plan, the
hypothesis review, fork vs. upstream, dated version checks, and the closed queue rows Q1-Q5, Q7, Q8 and Q11) are in
[`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md); headings below that point there
keep older links working.

## `amd-engine` optimization ideas (2026-12-13)

Actionable follow-ups for our adopted `qwen4-sc117-amd` / `360k` default (`Maggus407` `6982072` + `jaro` `5329fb2`), combining transferable ideas from the [`kazuho/citron` desk review](SOURCES-upstream.md#citron-vulkan-engine-desk-review-2026-12-13) and the 12 upstream commits in `Maggus407` `6982072..33151a4`. Nothing below is built or measured yet.

| # | Item | Expected gain / value | Effort | Trigger to start | Gate to adopt |
|---|---|---|---|---|---|
| A1 | Per-block `madvise(MADV_WILLNEED)` in `crates/model/src/ple/gather.rs` (`window_into` / `prompt_into`, learned from `citron` `src/weights.c:30-38`) | Recovers most of our measured `PLE_POPULATE=0` vs. `=1` cold-token gap (172–180 vs. 205 tok/s prose; Citron cut cold PLE gather 691 → 74 ms, +55% cold TG) with **0 extra RAM/zram** on 31.25 GiB | tiny (~15 LOC patch + rebuild) | ready anytime | A-B-A on cold/warm 33K & 259K with `AMD_ENGINE_PLE_POPULATE=0`, 0 zram/alloc warnings, exact greedy parity |
| A2 | Rebase SC117 patch series + untiered-KV guard onto `Maggus407` `33151a4` (or newer) | `#13` speculative router F32 parity, `POST /unload` + auto-reload (desktop/gaming coexistence), `--park`/`--park-budget`, token-ID reasoning/tool delimiters, prompt-tile n-gram dedup, trimmed padded experts | small–medium (merge 17 patches, or pull if `jarojarojaro-jaro/7900-xtx` rebases first) | `jaro` rebases, or when wanting `/unload` + `#13` fix | `cargo test`, `verify_sc117_kernels` 0 fail, `sc117_oracle_parity`, 33K/259K A-B-A + coding suite 6/6 |
| A3 | Native Vulkan DFlash2 in `amd-engine` (Maggus already landed CPU reference `crates/reference/src/dflash.rs` + offline `dflash_taps`/`dflash_replay`, `TODO DF1/DF3`; Citron proves 310.6 tok/s `T=1.0` 65K Python with Q8_0 drafter + BF16 selectors, ~299 MiB VRAM, DeltaNet commit-recompute `-420 MiB`, and `AdaptiveWindow`) | +15–30% code decode if deep-context (259K–337K) stays flat; prose/Spanish likely needs MTP3 + `q4x-es` fallback or hybrid | waiting on upstream GPU path | `Maggus407` lands GPU DFlash2 (or Citron fixes 256K dropoff + vision + harness API) | Beats `amd-engine` MTP3 at 33K **and** 259K on code without regressing prose/Spanish or breaking `360k` + vision VRAM margin |
| A4 | Sampling & leak-guard knobs from Citron: phase-split `--reasoning-temperature` (`<think>` vs. answer) and answer-only `--langfix` v4 | Quality/token-efficiency lever (`--reasoning-temperature` folds into `B10`); `--langfix` is a zero-LoRA CJK-leak guard for future quants (currently 0 leaks on SC117) | small (~30 LOC for split temp) | during `B10` effort sweep, or if a future quant leaks CJK | Coding suite solve rate / token budget improvement (`B10`), no speed regression |

## Qwen4 speed backlog (2026-12-09, waiting on upstream)

Not urgent: the default `qwen4-sc117-avalon` / `262k` stays as is while engines and quants mature. Re-check the
triggers at each [upstream watch](sop/upstream-watch.md); start an item only when its trigger fires. Baseline at
259K: 121.7 prose / 127.6 code tok/s, about 39% of the 309.1 tok/s decode ceiling
([qwen4.md](models/qwen4.md)). Sources and dates:
[SOURCES-upstream](SOURCES-upstream.md#qwen4-speed-research-strata-rdna3-dflash2-and-low-ram-strata-2026-12-09).
Gains below are estimates from third-party data, not local results. A single-stream 10x is out of reach (bandwidth
ceiling); a realistic software target is 1.1-1.4x at 259K (reviewed by a four-model council on 2026-12-09).

| # | Item | Expected at 259K | Certainty | Effort | Trigger to start | Gate to adopt |
|---|---|---|---|---|---|---|
| B1 | Profile one Avalon decode step at 259K (rocprof / ggml timers: FA/KV, MoE, draft head, launches) plus a PLE `majflt` check with `--cache-ram 0` | 0% (picks B4 vs. B2 vs. B3) | high | 0.5 day | before any of B2-B4 | n/a |
| B2 | DFlash2 drafter on Avalon. First a ~2 h probe on a stock llama.cpp build with `#33695` (acceptance in tok/step and VRAM at 150-259K on real coding traces, SC117 IQ3_XXS); port to Avalon only if the probe passes | vs. MTP `n=2`: code -20..+40%, prose likely negative without an MTP fallback (`#33695` compares against no speculation, and the prose probe accepted 17%) | low | probe 2 h; port 3-5 days + rebases | `#33695` merged, or Avalon ships Qwen4 DFlash2 | probe: code >=3.0 tok/step at >=200K and >=2 GiB VRAM free; adopt: +15% turn wall time on replayed sessions, exact greedy parity, no prose regression or a per-request MTP fallback |
| B3 | D256 FlashAttention staging (llama.cpp `#31761`) on Avalon with `q8_0` KV | +5-10% | medium | ~1 day | merged upstream or in Avalon | A-B-A +3%, exact parity |
| B4 | Reduced MTP draft vocabulary (llama.cpp `#31031`); moot if B2 replaces MTP | +5-11% | medium | ~1 day | merged upstream or in Avalon, and B2 not adopted | A-B-A +3%, 2-turn replay parity |
| B5 | Strata-rdna3 + DFlash2 at a 270,336 window (`--resident-experts`, no `--kv-grow`); full plan in local `odd/plans/` | +30-85% on a 128 GB host; no evidence on 32 GB | low | 3-5 days, 60-85 GB disk | `TODO(q4ctx)` closed (exactness), plus a <=32 GB Qwen4 DFlash2 report | end-to-end turn wall time >=1.5x Avalon on replayed sessions, turn-2 reuse >=99%, no stall >1 s, teacher-forced logit check |
| B6 | New abliterated quant whose experts hit Avalon's FP16 WMMA MoE prefill kernel (`moe-f16.cu`) and fits 31.25 GiB RAM | prefill +, quality + | medium | 1 day | HF release | standard six gates |
| B7 | **Closed 2026-12-10, rejected**: `-md` MTP `Q8_0` cut to `latin.bin` (62,102 ids) on Avalon `26bffaeb4` vs. embedded MTP `n=2` | code 33K/259K -19.0%/-33.1%, prose -5.0%/-5.5% vs. embedded (noise 2.1-7.3%) | measured | done | — | Both `-md` legs fault the mmapped n-gram table (180K-270K steady `majflt` vs. ~0-2K embedded): paging, not structural; [write-up](../results/20261210-qwen4-avalon-main-b7/README.md) |
| B8 | Abliterated `IQ3_KS`/`IQ3_K` hybrid of Qwen4 (freriadoc recipe): requantize up/gate to `IQ3_KS`/`IQ3_K` and down to `IQ4_NL`/`Q2_0` from an abliterated BF16 with an imatrix so all 40 layers hit `moe-f16`; the Qwen3.8 hybrid beat both ISTA quants on PPL | prefill +, quality + | medium | 1-2 days + 114 GB download + quantize tooling for the Avalon type ids | Avalon's `quantize` recipe is public, or freriadoc builds it | <= ~16.9 GB GPU weights, the six gates, quality suite and refusals |
| B9 | Profiling + forced-accept oracle (lxe methodology): fold into B1 a per-phase profiler, a bytes-per-token roofline and a forced-accept MTP upper bound at 33K/259K | 0% (bounds B2-B4 and B7) | high | 0.5 day (inside B1) | before B2-B4 and B7 | n/a |
| B10 | Thinking-effort sweep for the harness: coding suite x `off`/`low`/`high`/`xhigh` (Qwen4 template levels, no `medium`) under omp and Pi; omp sends `reasoning_effort` (only `low`/`high` work today: `medium`/`minimal` unknown to the template, `off` needs `enable_thinking: false` too); Pi sends only `enable_thinking` | quality/tokens, not tok/s | medium | 0.5-1 day | user request 2026-12-10 | solve rate, output tokens, wall time per level |
| B11 | Harness-adapter A/B (LoRA via `--lora`, thinking on): `jamesarslan/Qwen4-35B-A3B-Pi-Agent-LoRA` (Pi, GGUF), `wolfiesch/Qwen4-35B-A3B-omp-v3-lora` (omp, GGUF), then AtomicChat / `dymoo`; authors claim +1-6 pts or fewer tokens, no independent reproduction (one third-party test: +23% tokens) | 0..+5 pts solve rate, tokens -15..+20% | low | 0.5 day each | user request 2026-12-10 | `qwen4exp` arch + tensors bind on SC117; one server per arm, `--cache-ram 0`; coding suite x 3 seeds, MTP acceptance and tok/s unchanged |
| H1 | Hardware: +32 GB RAM (64 GB host) | cheap enabler, speed unproven: unlocks B5 at 270K and `Avalon-IQ4K` (quality; TRIED: viable on >=64 GB); no 64 GB Strata 256K number exists | high for fit, low for speed | purchase | user decision | re-run B5 and the IQ4K trial |
| H2 | Hardware: second RX 7900 XTX | largest evidenced speed lever, unverified on our stack: Strata TP 279.2 / 312.6 tok/s at 256K (maintainer, 2 GPUs, all experts resident to 512K) | medium | purchase | user decision | B5 gates on 2 GPUs |

### Contribution routes (2026-12-10)

Where our data could answer an open upstream item. Each entry needs our own measurement first and the user's OK
before anything is posted; the claim rows behind them are in
[`SOURCES-upstream.md`](SOURCES-upstream.md#qwen4-improvement-levers-and-contribution-routes-2026-12-10-deep-scout).

**Policy (2026-12-10, user decision):** we contribute only where AI-written posts are allowed. Avalon's
[`CONTRIBUTING.md`](https://github.com/freriadoc/Avalon/blob/main/CONTRIBUTING.md) item 5 forbids AI-written
issues, PRs and comments, so the Avalon routes below are **dropped** (drafts stay local). llama.cpp allows them
with the AI-disclosure footer of its `AGENTS.md`; `lxe/inference-optimization` takes agent PRs.

- [Avalon](https://github.com/freriadoc/Avalon/issues): `IQ3_XXS`/`IQ3_S` in `moe-f16.cu`, with our 0/40-layer data, and making `--spec-draft-vocab` reach an embedded MTP head instead of silently ignoring it.
- [Avalon #133](https://github.com/freriadoc/Avalon/pull/133): a gfx1100 262K A-B-A of its KV take-back removal, tested on gfx1030 only.
- omp: **closed**, the Qwen4 `low`/`high`/`xhigh` ladder landed upstream ([#22031](https://github.com/can1357/oh-my-pi/pull/22031), in omp 19.4.7+; we run 19.4.11); reading levels from `/props` was declined by the maintainer in [#13454](https://github.com/can1357/oh-my-pi/issues/13454).
- Avalon: accept `reasoning_effort: off` without `enable_thinking: false` (HTTP 500 "Conflicting thinking settings" today); a gfx1100 single-slot data point for [#136](https://github.com/freriadoc/Avalon/issues/136) (10-cycle `--cache-ram` restore soak clean on `26bffaeb4`).
- Avalon benchmark data: a PR like [#118](https://github.com/freriadoc/Avalon/pull/118) carrying our 33K/259K numbers.
- [llama.cpp](https://github.com/ggml-org/llama.cpp): gfx1100 numbers for [#33992](https://github.com/ggml-org/llama.cpp/pull/33992), [#31751](https://github.com/ggml-org/llama.cpp/pull/31751) and [#34229](https://github.com/ggml-org/llama.cpp/pull/34229) on the same probe.
- [Strata](https://github.com/Niko1221/Strata): XTX data for [#9054](https://github.com/Niko1221/Strata/issues/9054), [#9212](https://github.com/Niko1221/Strata/issues/9212) and [#9237](https://github.com/Niko1221/Strata/issues/9237).
- [lxe/inference-optimization](https://github.com/lxe/inference-optimization): **opened [PR #7](https://github.com/lxe/inference-optimization/pull/7) 2026-12-10** (B7 `-md` paging as a RAM-headroom negative result on the pre-warm entry). Earlier idea: a gfx1100 Qwen4 entry for `IQ3_XXS`/`IQ3_S` MoE prefill and one for ROCm 10.2 with a 21.8 GB mmapped PLE table in 31.25 GiB RAM ([triage](SOURCES-community.md#lxeinference-optimization-2026-12-10)).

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
| Q6 | Quality of the 2-3 fastest arms: GSM8K 192 greedy + multi-needle 32K/128K/245K | `run.sh <arm> quality` | 3 1 2 3 | GSM8K >= 186/192, needles >= production's 35/36 | after Q1-Q5 |
| Q6b | Coding suite (6 tasks) + 68-case 240K retrieval on the default `qwen4-sc117-avalon` / `262k` (STATUS open question 3; the 27B baseline is 6/6) | `bench/coding_suite.py`, [design](#coding-suite-design-b1a-2026-10-18) | 3 1 2 3 | Records quality parity or a gap vs. the 27B; gates every quality-affecting change below | **open**: stage 5 of the Qwen4 round was skipped by the user (2026-12-06), so the gate has not run |
| Q6c | archmag3 self-distilled DSpark `mtp.safetensors` (rev `016bfa29`, sha256 `426bfcfa…`, 636 MB) drop-in on the production arm | `raw/run.sh nibmain-sd` vs. `nibmain`, same session | 2 1 1 2 | Author: tokens/step 2.90 -> 3.20, speed +1.3% median on NVIDIA. On nib the time per drafter step is ~constant (57-62 tok/s per step, [round](../results/20261129-inkling-engines/README.md)), so tokens/step should carry into tok/s: adopt with tok/s up at >= 3 depths and GSM8K >= 186 (losslessness untested upstream) | **done 2026-11-29, not adopted**: tokens/step and tok/s within noise ([round](../results/20261129-inkling-engines/README.md#self-distilled-dspark-drafter-archmag3-queue-q6c-2026-11-29-2348-0000)) |
| Q9 | Qwen4 day one: `Qwen4-35B-A3B` (released 2026-12-03; no 27B or Flash yet) | [new-model SOP](sop/new-model.md#qwen4-day-one-checklist), [compatibility notes](models/qwen4.md) | 3 1 2 3 | C1 gate below | **done 2026-12-06**: `qwen4-sc117-avalon` / `262k` on Avalon `fb78456b1` is the launcher default; stages 1-3 measured, stage 4 (`-ub`, MTP n) stopped on GPU contention, stage 5 (coding suite + 240K retrieval) skipped — see Q6b ([DECISIONS](DECISIONS.md), [qwen4.md](models/qwen4.md#stage-4-6-status-2026-12-06)) |
| Q10 | llama.cpp engine refresh for the Qwen 27B profile (b12847+ with the `q5_1` V TILE patch rebased) | 240K pair per [update-engine SOP](sop/update-engine.md) | 1 1 2 2 | 240K pair within noise or better, FA tests pass | **moot 2026-12-09**: Q9 adopted Qwen4, so the 27B is a measured reference, not a profile to refresh |

Rows Q1-Q5, Q7 and Q8 closed between 2026-11-29 and 2026-12-01 (nib prefill and adoption, the HIP runtime
under nib, Project Maya, tintero PR #60, `--ubatch 1024`, nib PR #18 above 262K, and Unbound v3's user
decision) are in
[`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#experiment-queue-rows-closed-2026-11-29-to-2026-12-01-moved-2026-12-08).
Q11 closed on 2026-12-09, when Strata left the setup; its row is in
[`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#experiment-queue-rows-closed-2026-12-09-moved-2026-12-09).

Not to re-propose (lost here, [TRIED](TRIED.md)): `-ub 1024/2048` and `-np > 1` on llama.cpp, `--spec-draft-n-max 4`,
quantized MTP draft KV, Vulkan, `GGML_CUDA_GRAPH_OPT=1`, LTO, KV `q4_0/q4_0`, `IK2_KV=fp4-global`/`fp8-global`, nib
`bdc9307`, tintero `dc52e6f` + DFlash2, Strata + GSQ-RCO on a file that fits VRAM, DFlash2 on nib (field report:
equal to DSpark, [nib #17](https://github.com/Chromadera/nib/issues/17)), nib PR #18 at 524K (GPU reset, 2026-11-29).

## Current plan (2026-10-18)

Superseded by the [2026-11-29 queue](#experiment-queue-2026-11-29); archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#current-plan-2026-10-18).

### Next batch (2026-10-23)

Archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#next-batch-2026-10-23).

## Coding suite design (B1a, 2026-10-18)

Implemented in `bench/coding_suite.py`; full design notes archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#coding-suite-design-b1a-2026-10-18).

## llama.cpp PR #29509 local trial (2026-10-04)

Archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#llamacpp-pr-29509-local-trial-2026-10-04).

## Executable optimization queue review (2026-10-03, not run)

Archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#executable-optimization-queue-review-2026-10-03-not-run).

### Queue reconciliation and priority

Archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#queue-reconciliation-and-priority).

### New T29: native quantized-KV multi-query verify kernel (2026-10-18, not started)

Archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#new-t29-native-quantized-kv-multi-query-verify-kernel-2026-10-18-not-started).

#### Cheaper route via llama.cpp PR #30792 (2026-10-22)

Completed and adopted (`hip-kvmix` TILE patch); notes archived in [`archive/engines-experiments-2026.md`](archive/engines-experiments-2026.md#cheaper-route-via-llamacpp-pr-30792-2026-10-22).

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
Nothing here changes a setting; the ceiling row was run on 2026-12-02, the KV A/B is still open.

| Candidate | Variable | Why it might matter | Kill criterion |
|---|---|---|---|
| Theoretical decode ceiling for the current profile (bytes read per token ÷ measured VRAM bandwidth, MTP acceptance applied), the skill's `references/ceilings.md` method | None: arithmetic plus one bandwidth measurement | Tells whether ~40 tok/s is near the card's limit or whether engine work still has room; lets a target be rejected before measuring | Not a speed change; **done 2026-12-02**: [`ceilings.md`](measurements/ceilings.md) holds the measured baseline and each setup's ceiling range ([result](../results/20261202-hw-ceilings-272w/README.md)) |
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
| Strata `strata-engine` 0.1.65 | Pack-based engine, now with RDNA3 Flash-Next gains (prefill 1.44-2.10x, decode +17-22%) | A different runtime with its own packs and a RAM-bound install; was the optional second engine, not a llama.cpp replacement ([review](archive/strata-2026.md#review-2026-11-22-v0218-and-v0219)) | Retired 2026-12-09 |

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
| [lxe/inference-optimization](https://github.com/lxe/inference-optimization) | Living technique library (19 categories, YAML-frontmatter entries, SQLite FTS search) with native gfx1100/ROCm and Qwen4 entries, read at `65bb1092` ([`SOURCES-community.md`](SOURCES-community.md#lxeinference-optimization-2026-12-10)); triage of its entries against backlog B1-B8 is in that section; re-read its changed entries before a speed campaign. | Every number third-party; mechanisms transfer, values do not |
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
