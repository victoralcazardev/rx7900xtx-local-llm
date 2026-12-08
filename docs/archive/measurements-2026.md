# Measurement archive (2026): Qwen3.8-27B depth, speculative decoding and engine screens

Evidence from the Qwen3.8-27B era moved out of [`docs/measurements/`](../measurements/) on
2026-12-08, so each live topic doc keeps only the current conclusion, the conclusions that still
apply and one pointer per moved section ([`STYLE.md`](../STYLE.md) §7-§8). Text is verbatim; only
relative links were re-based for this folder. The runs stay where they were measured, in `results/`
(immutable, [`results/INDEX.md`](../../results/INDEX.md)); every live heading stayed in place as a
pointer, so existing `#anchors` still resolve there.

## From `measurements/speculative.md`

### MTP vs. DFlash2 vs. n-gram, empty context

IQ3_S-mtp, 128K, KV q8/q8, vision enabled, ROCm b11160. Method: 3 content types, 1500 tokens per
prompt, `seed 42`, vendor Qwen sampling (temp 1.0). Draft model for DFlash2:
[`z-lab/Qwen3.8-27B-DFlash2-GGUF`](https://huggingface.co/z-lab/Qwen3.8-27B-DFlash2-GGUF) (Q4_K_M
1.1 GB / Q8_0 2.0 GB), `-md <draft> -ngld all`.

| Configuration | New code | Reasoning | Edit given code | VRAM |
|---|---:|---:|---:|---:|
| No speculation | 38.4 | 38.3 | 38.1 | 17.8 GiB |
| **MTP n=2** | **57.7** (54%) | **68.8** (74%) | 63.2 (65%) | **19.7 GiB** |
| ngram-map-k4v + MTP n=2 | 57.8 (54%) | 63.3 (61%) | **67.1** (58%) | 19.7 GiB |
| DFlash2 Q4_K_M n5 p0.4 | 49.9 (44%) | 69.4 (60%) | 59.4 (53%) | 20.3 GiB |
| DFlash2 Q8_0 n5 p0.4 | 46.6 (41%) | 71.3 (64%) | 59.0 (55%) | 21.2 GiB |
| DFlash2 Q4_K_M n7 (z-lab's example) | 44.9 (26%) | 67.8 (47%) | 47.0 (28%) | 20.6 GiB |
| ngram-map-k4v + DFlash2 Q8_0 n5 p0.4 | 46.6 (41%) | 70.4 (58%) | 65.0 (54%) | 21.2 GiB |

Generation tok/s (accepted-draft percentage in parentheses).

- DFlash2 only beats MTP on reasoning (+1-4%), loses 6-20% on code, and costs 0.6-1.5 GiB more. With
  24 GB VRAM and a 262K target, it doesn't pay off. A third-party figure (QingYis, 68 tok/s on
  reasoning with DFlash2) matches MTP's number here.
- ngram-map-k4v stacked on MTP: +6% editing code (repetitive content), −8% reasoning, **single
  sample**. Candidate for a "coding agent" profile; needs repetition before adopting.
- This comparison is **with an empty context**. DFlash2's draft metadata
  (`dflash.attention.sliding_window 2048` across its 5 layers) shows its attention uses a **2K
  sliding window**: its cost and KV don't grow with context, while the MTP layer attends to the
  full context in f16. A user with an RTX 3090 and this same model (@ItsmeAjayKV, 2026-09-14, no
  published method) reports DFlash2 beating MTP at every depth. **This needed repeating at ~190K**
  before trusting "MTP is better" for long-context use — see the 190K result below, where DFlash2
  is measured directly and does not reproduce that claim on this GPU.

### n-gram stacked on MTP: how llama.cpp combines them (source reading, 2026-09-29)

Read in `common/speculative.cpp` on llama.cpp master (last commit touching it: f1ea206,
2026-09-28). **Not verified: that b11160 (our engine) has the same behavior, and any speed gain on
this card.**

- `common_speculative_init` builds the implementations in a **fixed priority order**, not the
  order given in `--spec-type`: ngram-simple, ngram-map-k, ngram-map-k4v, ngram-mod, ngram-cache,
  then draft-simple, draft-eagle3, draft-mtp, draft-dflash, draft-dspark.
- `common_speculative_draft` calls each implementation in that order and stops at the first that
  returns a non-empty draft. With `draft-mtp,ngram-mod`, ngram-mod drafts whenever its hash pool
  has a match; otherwise MTP drafts. `docs/speculative.md` upstream says the same: "If a draft
  model is combined with a draftless decoding the draftless decoding has higher precedence."
- Draft length: `common_speculative_n_max` takes the max over the enabled types (draft types use
  `--spec-draft-n-max`, ngram-mod uses `--spec-ngram-mod-n-max`), so `--spec-draft-n-max 3` does
  **not** cap ngram-mod drafts (up to 64 by default).
- There is no acceptance- or cost-based gating: if an n-gram matches, its draft is used. (Contrast:
  the Strata engine's prompt lookup drafts only where measured acceptance and cost say it pays;
  see `docs/SOURCES.md`.)
- ngram-mod: rolling LCG hash of the last n tokens -> next token, ~16 MB, pool shared across
  slots, variable draft length. Upstream notes small n is not recommended and dense models can
  lower `--spec-ngram-mod-n-min`/`--spec-ngram-mod-n-max`. b11160 `--help` defaults: n-match 24,
  n-min 48, n-max 64.
- Upstream: [PR #28391](https://github.com/ggml-org/llama.cpp/pull/28391) (open, unmerged as of
  2026-09-29) would enable ngram-mod by default and make `--spec-type` additive
  (`--spec-type draft-mtp` -> `[ngram-mod, draft-mtp]`); once an engine update includes it, the
  current profile would silently become MTP + ngram-mod, so re-measure then.
  [Issue #27839](https://github.com/ggml-org/llama.cpp/issues/27839) (open): a reporter says
  `--spec-type draft-mtp,ngram-mod` works on Qwen3.8-27B (Vulkan, gfx1151) in passing, no numbers;
  the bug there is combining it with an external `-md` draft.
  [Issue #25618](https://github.com/ggml-org/llama.cpp/issues/25618) (open): greedy output
  diverges from vanilla with draft-mtp/draft-dspark.

**Why the 2026-09-24 result is not enough**: it is a single sample, at n=2 (the adopted profile is
n=3), with ngram-map-k4v (not ngram-mod), at empty context only (the adopted profile runs at up to
240K fill).

**Expected shape (hypothesis)**: helps repetitive agentic edits, where long verbatim spans are
copied; may hurt reasoning, where a match is a poor predictor and a long wrong draft costs a
verification pass.

**Run on 2026-10-03** (results in "Current conclusion" above). The commands as prepared:

```
# empty context, 6 tasks x 3 seeds
systemd-inhibit --what=sleep:idle --mode=block env IA_BENCH_INHIBITED=1 BENCH_SERVER=... BENCH_MODEL=... \
    python3 bench/spec_bench.py --run --variants mtp3 mtp3-mod mtp3-moddef mtp3-map --tag ngram-stack
# 240K fill
systemd-inhibit --what=sleep:idle --mode=block env IA_BENCH_INHIBITED=1 BENCH_SERVER=... BENCH_MODEL=... BENCH_WIKI=... \
    python3 bench/spec_depth_bench.py --run --depth 240000 --variants n3 n3-mod n3-moddef --reps 3 --tag ngram-stack --extra "-ub 256"
```

`mtp3-mod`/`n3-mod` use n-match 24 / n-min 8 / n-max 32; `mtp3-moddef`/`n3-moddef` use the
upstream defaults (24 / 48 / 64). `spec_depth_bench.py` does not hardcode `-ub 256`, so the
command passes it via `--extra` to match the adopted profile (its greedy temperature 0 makes
`--top-p` irrelevant).

**Community data (verified 2026-09-29, not reproduced here)**: the closest public match to the
`mtp3-moddef` arm is stew675's Qwen3.8-27B greedy run (PR #27210 comment, 2026-08-22): MTP n=3
alone 51.63 / 55.81 / 69.20 / 81.80 tok/s (reasoning / prose / code / recall) vs. MTP n=3 +
ngram-mod 51.66 / 55.92 / 68.42 / 324.32. So the only large win reported is verbatim recall; new
code, prose and reasoning are unchanged. No published agentic-coding trace exists, so the `agent`
task (return a full file with one change) is the one to watch. Risk: issue #23577 (`////`
repetition loops after long sessions, reportedly faster with ngram-mod) and PR #25819 (WIP
stuck-loop escape for ngram-mod). Details and links in `docs/SOURCES.md`.

**Decision rule**: adopt only if the agent/editing tasks gain beyond seed noise and the reasoning
and code tasks do not lose, at both empty context and 240K, **and** no arm shows runaway
repetition (for example a `////` run or `predicted_n` hitting the cap on a task that normally
stops). Otherwise record it here as not adopted.

### A/B at 190K (`-c 204800`, KV q8/q8): kvmix vs. vec4, MTP n=2

One server per variant; 190,000-token document + 3 tasks (essay, literal copy, code); temperature 0;
400 tokens max, natural EOS. First request per task does the prefill (not counted), second reuses
the cache (`cache_n` 189,979-189,983).

| Engine | Essay | Copy | Code | Accepted/proposed (essay, copy, code) |
|---|---:|---:|---:|---|
| **kvmix (b11160 + ROCm 10), n=2** | **25.2** | **29.4** | **22.1** | 238/321, 261/275, 215/365 |
| vec4, n=2 | 21.6 | 24.5 | 18.5 | 241/313, 261/275, 215/365 |

- **With 200K reserved and q8/q8, the current engine stays above 20 tok/s at 190K on all three
  tasks** (temperature 0: an optimistic acceptance rate, see [`depth.md`](../measurements/depth.md)).
  Switching task reuses 189,467 tokens of cache and only reprocesses ~515 (end-of-document
  checkpoint).
- **vec4 is 14-17% slower: discarded.** The TILE-converts-KV-to-f16 hypothesis above is **confirmed**
  (own code reading + an independent source below), but the VEC-based fix is worse: VEC doesn't
  apply the GQA optimization and, with 3 tokens, reads the KV twice (2 blocks of 2 columns), as the
  external audit predicted. vec4 with n=3 was not measured. The `...-kvmix-vec4` engine is kept only
  as a reference.
- Even with matching acceptance rates, vec4 changes the numerics (VEC quantizes Q to q8_1), so
  accepted-draft counts differ slightly (321 vs. 313 for essay).

### DFlash2 and the "native q8 KV" fork, at 190K

Same method as the 190K A/B above. VRAM = per-process fdinfo maximum by phase. ms/step = generation
time / (generated − accepted), warm turn.

| Variant | Essay | Copy | Code | ms/step | VRAM ready → peak | Prefill @190K |
|---|---:|---:|---:|---:|---:|---:|
| **kvmix, MTP n=2** (reference) | **25.2** | **29.4** | **22.1** | 97.7 | 20,712 → **21,679 MiB** | 487 tok/s |
| kvmix, DFlash2 Q4_K_M n=5, p-min 0.4 (GGUF without MTP) | 21.3 | 26.5 | 22.2 | — | 21,440 → 21,979 MiB | — |
| Fork stew675 v16 (`ebbb18522`), MTP n=2, native q8_0 (auto) | 26.5 | 30.1 | 22.4 | 95.4 | 20,033 → 21,847 MiB | 489 tok/s |

GTT stayed at 8 MiB and 0 evicted for all three; hotspot peaked at 103°C.

- **DFlash2 does not beat MTP at 190K**: slower on essay and copy, ties on code, +300 MiB. The
  @ItsmeAjayKV (RTX 3090) claim from the empty-context section above does not reproduce here.
  **Discarded.** DFlash2 n=3 was not measured (deprioritized).
- **DFlash2 n=7 at 240K on b11454 (2026-10-06, T28)**: the third-party "`--spec-draft-n-max 7`"
  tip, ggml-org `dflash-Qwen3.8-27B-Q4_0` draft (same drafter), no p-min, adopted KV/`-ub 256`.
  vs. MTP n3-map: essay 16.67 vs. 25.94 (-36%), copy 21.57 vs. 45.94 (-53%), code 20.48 vs. 19.33
  (+5.9%); fits 262K at 22,617 MiB. Not adopted —
  [`results/20261006-t28-dflash2-n7-240k/`](../../../results/20261006-t28-dflash2-n7-240k/README.md).
- **"Native q8" fork** ([stew675/llama-cpp-rdna-boosts](https://github.com/stew675/llama-cpp-rdna-boosts),
  `GREEDY-PURITY.md` §14 and `V4-NATIVE-Q8-KV-PLAN.md`; same TILE-converts-to-f16 finding as above,
  independently documented): reads q8_0 KV directly in TILE/MMA instead of converting to f16. It
  claims −758 MiB VRAM for a 27B model at 204,800 context, `-ub 512`, q8_0/q8_0 only. Measured here:
  `ready` VRAM drops 680 MiB (close to the claim), but **prefill peak is 170 MiB higher**, and the
  per-step cost only improves ~2.5% (97.7 → 95.4 ms). Per-task tok/s differences also mix in
  different text (different code base, different hashes). **Not adopted** — experimental fork on an
  older upstream base. Engine kept as
  `llama-rdnaboosts-v16-ebbb18522-rocm10-gfx1100` (`test-backend-ops -o FLASH_ATTN_EXT` with
  hsk=256 and q8_0: 10/10 OK). `GGML_CUDA_FA_KV_NATIVE=0` (old f16 path) was not isolated against the
  auto (native) mode separately.
- Cost model: at 240K, one MTP n=2 step costs ~117 ms whether acceptance is 90% or 58% (see
  [`depth.md`](../measurements/depth.md)) — tg ≈ steps/s × tokens/step, so **it's mostly the
  acceptance rate that drives tg**, not the per-step cost varying. A step of n=2 costs ~1.9x a
  single non-MTP token (ideally it should be 1.1-1.3x) — that overhead is the real target to fix.
  The "native q8" fork's 2.5% improvement shows the f16 conversion is only a few ms of the ~98 ms
  step; the rest is the attention computation itself over the long KV, plus the draft steps. Without
  per-kernel profiling, the bulk of the overhead is still unexplained.
- Not measured (deprioritized this session): kvmix without MTP at 190K, MTP n=3, `--spec-draft-p-min`
  sweep, temperature 1 with multiple seeds.

## From `measurements/depth.md`

### Depth matrix at 262K target (128K / 240K, `llama-server`, 400-token response)

Profile under test: IQ3_S-mtp, `-c 262144`, KV `q8_0/q5_1`, MTP n=2, no vision, `-np 1`.

| Case | Prompt tokens | Mean pp | **tg** | MTP | Peak total VRAM* | GTT at end |
|---|---:|---:|---:|---:|---:|---:|
| Case A: q8/q5_1 + MTP (ROCm 10 kvmix) | 130,250 | 586 | **27.5** | 58% | 24,260 MiB | 537 MiB |
| Case B: q8/q5_1 + MTP (ROCm 10 kvmix) | 239,314 | 430 | **23.8** | 90% | 24,373 MiB | 542 MiB |
| Case C: q8/q8, no MTP (official) | 130,250 | 607 | 23.7 | — | 23,112 MiB | 527 MiB |
| Case D: q8/q8, no MTP (official) | 239,314 | 453 | 16.0 | — | 22,912 MiB | 525 MiB |
| Case E: Case B + `-ub 256` | 239,314 | 412 | 19.4 | 63% | 22,983 MiB | **1,304 MiB** (warning) |

\* Total VRAM includes the desktop, which **varied between ~0.3 and ~1.1 GiB** within the same
session (0.44 GiB at 18:00, 1.09 GiB at 22:00, 0.28 GiB at 23:00) — these totals aren't comparable to
each other. Per-process VRAM via fdinfo (see [`memory.md`](../measurements/memory.md)) is the
reliable metric used from this point on.

- The 262K target profile clears 20 tok/s at 240K (23.8) here, and MTP gives +49% vs. not using it
  (16.0) — but this is a **single sample per case**, one content type (English summarization). MTP
  acceptance varies a lot between runs (58-90%). **Statistically thin** — see the corrected 240K
  measurement below. The +49% figure compares Case B (kvmix, q8/q5_1, 90% acceptance) with Case D
  (**official engine, q8/q8**) — it mixes engine, KV type and an unusually high acceptance rate, so
  it doesn't isolate MTP's effect. With 58% acceptance (see the 240K result below), it would be
  **~+15%** vs. the same Case D. The no-MTP reference with kvmix q8/q5_1 at 240K was measured on
  2026-09-27: **11.2 tok/s** (vs. 23.3 with MTP n=3 on the same flags, **+109%**), and a same-engine
  q8/q8 spec-off control read 14.9 — see
  [`speculative.md`](../measurements/speculative.md#mtp-vs-spec-off-at-240k-fill-adopted-profile-2026-09-27)'s
  "MTP vs. spec-off at 240K fill" and
  [`../../../results/20260927-depth-240k-none-vs-n3/`](../../../results/20260927-depth-240k-none-vs-n3/).
- **Update, 2026-09-26** (current default profile, MTP n=3, q8_0/q5_1, 262K, 240K fill): `-ub 256`
  shows **no spill** — system GTT 662-678 MiB vs. 642-680 MiB with `-ub 512`, per-process GTT
  8 MiB, 0 evicted, process VRAM 22,630 MiB vs. 22,980 MiB with `-ub 512`. This supersedes the
  2026-09-24 reading below (Case E), which used the older MTP n=2 depth matrix at a different
  profile stage. See [`memory.md`](../measurements/memory.md)'s "`-ub 256`" section and
  [`../../../results/20260926-ubatch256-262k/`](../../../results/20260926-ubatch256-262k/).
- **2026-09-24 (superseded by the update above)**: Case E (`-ub 256`) appeared to make things
  worse: ~770 MiB more spilled to GTT (silent overflow, see
  [#26432](https://github.com/ggml-org/llama.cpp/issues/26432)), and both tg and pp dropped
  relative to the `-ub 512` default at the time.

### 128K and 240K with fdinfo, and the aborted first 240K attempt

- **128K** (single sample, method described in [`../BENCHMARK-FORMAT.md`](../BENCHMARK-FORMAT.md)):
  262,144 reserved, q8_0/q5_1, MTP2, no vision, 128,000 exact prompt tokens, 1,500-token output,
  cache reuse 0, no truncation, seed 43. MTP accepted 787 of 1,423 drafts (55.3%). Prefill 587.64
  tok/s / 217.82 s; generation **26.99 tok/s** / 55.53 s; full request 273.39 s. The >20 tok/s bar
  is met in **this single sample**. Per-process fdinfo peak: load/ready 21,895.31 MiB VRAM; prefill
  22,828.86; generation 22,828.96. GTT 8.07 MiB throughout, 0 evicted. Hotspot peaked 98°C in
  prefill, 95°C in generation (edge 77/76°C).
- A first **240K** attempt with the same profile did not finish: the client ran out of allotted
  tokens and canceled the request at 67,584 of 240,000 prompt tokens (27%, ~748 tok/s), the server
  was orphaned and stopped by hand. **Not a valid result** — repeated below.

### 240K with fdinfo (repeated, q8/q5_1 + MTP n=2, 262,144 reserved)

Prompt from `wiki.train` (English) with an instruction to write an essay in Spanish, 1,500 forced
output tokens (`ignore_eos`), followed by a warm turn (history + short question, 500 tokens).

| Case | Prompt | pp | **tg** | MTP | Warm turn: reused/new | tg warm | Peak process VRAM | Process GTT | Evicted | Hotspot |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 240K (a) | 240,000 | 430 | **18.4** | 58% | 239,996 / 1,544 | 16.7 | 22,832 MiB | 8.1 MiB | 0 | 102°C |
| 240K (b) | 240,000 | 428 | **18.4** | 58% | 239,996 / 1,544 | 17.2 | 22,832 MiB | 8.1 MiB | 0 | 105°C |
| 128K (reference) | 128,000 | 588 | 27.0 | 55% | — | — | 22,829 MiB | 8.1 MiB | 0 | 98°C |

- **No memory problem at 240K.** Per-process VRAM by phase: load 21,895 MiB → prefill 22,829 →
  warm turn 22,832. GTT 8 MiB, **0 evicted**. The silent GTT overflow from
  [#26432](https://github.com/ggml-org/llama.cpp/issues/26432) does not appear with `-ub 512`.
- **Warm cache works**: the second turn reuses 239,996 of 240,000 tokens and only processes the new
  ones (~4 s instead of ~9 min) — this is what real agent usage looks like.
- **Speed: 18.4 tok/s, below the 20 tok/s bar.** (a) and (b) used the same seed: this confirms the
  result **reproduces**, but they are not independent samples. The earlier Case B figure (23.8) used
  400 output tokens and a 90% acceptance rate — not comparable one-to-one.
- Not caused by temperature: the core stayed at 2,500 MHz. tg per 250-token window ranged 15.7-22.2
  tok/s and tracked MTP acceptance (43-81%). With this synthetic, hard-to-predict text (the model
  "thinks" by listing loose Wikipedia topics), **MTP barely helps at 240K**.
- Long prefills (7-9 min at full 303 W power) push the hotspot to 100-105°C (edge 78-83°C) even
  starting from a cold GPU (edge ≤55°C) — see [`thermals-power.md`](../measurements/thermals-power.md).

## From `measurements/engines.md`

### b11718 vs. b11454 + PR #29509 at 240K (2026-10-18)

Production profile, temperature 0, 3 cached reps per task after a cold warm-up, back to back
([results](../../../results/20261018-engine-b11718-vs-b11454-240k/README.md)). b11718 is faster where
the greedy text is identical (copy +1.2%), on essay (+2.5%) and in cold prefill (394.8 vs. 387.5
tok/s, +1.9%). The code task drops 8.2% (17.54 vs. 19.10 tok/s) because b11718 decodes a different
greedy text on which the MTP draft is accepted less often (0.431 vs. 0.502); that acceptance change
alone predicts -8.5% tokens per step, so the cost per step is unchanged. The planned 190K pair and
retrieval run were dropped at the user's request; the engine-update check is now this one 240K pair
([`../sop/update-engine.md`](../sop/update-engine.md)).

### Native q8_0/q5_1 TILE FlashAttention at 240K (2026-10-23)

Plain b11820 vs. b11820 + PR #30792 extended with a `q5_1` V loader (native dequant only for
`ne[1] <= 8`), production profile, temperature 0, 3 cached reps per task after a cold warm-up, back to
back ([results](../../../results/20261023-d1-pr30792q51-240k/README.md)). Greedy text identical on
every task in both arms. Decode: essay 26.15 → 31.11 (+19.0%), copy 45.50 → 53.78 (+18.2%), code
17.61 → 22.39 (+27.1%) tok/s. Cold prefill 396.0 vs. 393.6 tok/s, peak process VRAM 22,642 vs.
22,646 MiB. Plain b11820 equals b11718 (essay 26.22, copy 45.58, code 17.54 on 2026-10-18). Coding
suite on the patched build: 6/6, no regression vs. the b11718 baseline. Adopted.

**b11846 rebase (2026-10-24)**: b11846 + the same patch vs. b11820 + patch, back to back: +0.2 / +0.5
/ +0.2% essay/copy/code with identical text, prefill -0.3%, same VRAM, coding suite 6/6; adopted
([results](../../../results/20261024-engine-b11846-240k/README.md)). The b11820 + patch arm of that
run repeats D1's arm B (same text) at essay 33.12 vs. 31.11 (+6.5%), copy +1.2%, code +0.4%, with
matching clocks, power and temperatures: cross-session spread on this bench reaches ~6%, so only
same-session arms are compared.
