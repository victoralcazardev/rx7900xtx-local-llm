# Inkling-2-Mini (Thinking Machines) on Nib, `maya-ik2` and llama.cpp

> **Current launcher fallback (2026-12-01)**: `inkling2-mini-huihui-nib` / `262k-nib` — official
> `huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF` `GSQ-RCO/Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf`
> (sha256 `2c687e58…`, 11.43 GB, layers 8–12 non-expert ablated) on **Nib `1b74907` + PR #20 + thinking-cap patch**
> (`--ubatch 1024`, `--sparse-pages 224`, `q8_0` KV, vision ON: **16.60 GiB app / ~6.9 GiB free**, 114.1 / 109.7 / 97.5 /
> 98.0 tok/s at 7.8K–259K, GSM8K 47/48, needles 16/16; [round](../../results/20261201-huihui-gsqrco-tintero-nib/README.md)).
> `inkling2-mini-unbound-nib` / `262k-nib` (NVFP4-Mixed + Unbound v3.1 attention: 121.2 / 115.9 / 115.6 / 116.4 tok/s,
> pp 3,391–4,150, ~0.5–1.4 GiB free) stays wired as an optional speed alias; `inkling2-mini-unc-q8d` on `maya-ik2`
> stays as fallback. See [`STATUS.md`](../STATUS.md).

## Current state (2026-11-22, wired on the GodGMN fork)

- **In use since 2026-11-23: `inkling2-mini-unc-q8d` / `315k-maya`** (315,392 context, [run](../../results/20261123-inkling-315k/README.md); the launcher's no-alias fallback,
  not a recommendation) — the Abiray file with its head and
  non-expert attention/conv matrices re-typed to Q8_0 (experts byte-identical), so `maya-ik2` takes its planar Q8
  decode path: decode 106.1 / 98.2 / 90.0 / 68.9 tok/s at 512 / 8K / 32K / 128K (+7-11%), 1.3 GiB more VRAM,
  GSM8K 187/192 vs. 188/192. Engine `hip-port` `f472e94` since 2026-11-23. DSpark loads with rocBLAS's gfx1100 device
  pack but decodes 4-17% slower, not wired ([round 3](../../results/20261123-inkling-round/README.md#dspark-drafter-the-hiperrorinvalidimage-cause-fixed-slower-on-this-card)). Launch:
  `python3 scripts/launch.py inkling2-mini-unc-q8d --profile 262k-maya`
  ([round](../../results/20261123-inkling-round/README.md)). To rebuild the file from a new Abiray release:
  `python3 -I results/20261123-inkling-round/raw/retype_q8.py --src <Abiray.gguf> --dst <models_root>/Inkling-2-Mini-Uncensored-Abiray-q8dense/Inkling-2-Mini-Uncensored-IQ4_NL-q8dense.gguf` (the path `models.toml` reads).
- **Two profiles since 2026-11-22 (second pass)**: `262k-maya` on the `maya` backend (GodGMN's `maya-ik2` HIP
  port of `alesha-pro/maya-inkling-mini`) is the faster one: decode 95 / 63.6 / 51.1 tok/s and prefill
  1,894 / 1,292 at 512 / 128K / 262K, GSM8K 95/96, 262K retrieval 3/3, tool calls and prefix reuse working
  ([run](../../results/20261122-inkling-maya-vs-fork/README.md)). Launch:
  `python3 scripts/launch.py inkling2-mini-unc-q8d --profile 315k-maya` ([SOP](../sop/launch-model.md)); the IQ4_NL
  file's own `262k-maya` profile was removed on 2026-11-24 in favor of the faster q8d re-type. The llama.cpp fork profile
  `inkling2-mini-unc` / `262k-q8q8` (44.1 tok/s `smoke.py`, the only llama.cpp path that holds 262K here) was removed
  with its untyped file on 2026-11-27 ([`DECISIONS.md`](../DECISIONS.md)).
- **Sampling**: vendor `generation_config.json` sets only `temperature 1.0` (re-read 2026-11-22), so
  `top_p`/`top_k` stay at the engine default; the `top-p 1.0, top-k 0` of the Unsloth guide below is
  not the vendor's. Vendor warning: limit output tokens and agent turns (reasoning loops).
- **Why `q8_0`/`q8_0` and not the repo's `q8_0`/`q5_1`**: on this fork q8/q8 is faster (42.0 vs. 41.2
  tok/s), still leaves ~1.9 GiB of margin, and the fork's own tests do not cover `q8_0`/`q5_1`. KV
  parity against `f16` on this fork is not measured.
- **Fit, measured**: **upstream b12633 cannot run 262K on this card.** `--fit` projects 31,855 MiB
  against 24,358 MiB free, and 12,765 MiB of that is the **compute buffer** for the dense
  relative-bias attention mask, not KV (`q8_0`/`q5_1` is only 3,810 MiB). With all MoE moved to the
  CPU it still needs 1,799 MiB more, so `--fit` ends at 25/49 layer parts on the GPU: 4.5 tok/s
  generation, 10.0 tok/s prefill.
- **The GodGMN fork fits 262K**: `GodGMN/llama.cpp` branch `inkling-rdna3` (`cb0e46960`, tag `b12600`
  + 6 commits) computes the bias inside the FA kernel and runs 262K at 42.0 tok/s
  (`q8_0`/`q8_0`, 22,423 MiB) and 41.2 tok/s (`q8_0`/`q5_1`, 21,750 MiB); 64K `f16` 48.2 → 46.3
  tok/s at 19,022 MiB against upstream's 26.5 tok/s at 22,270 MiB
  ([results](../../results/20261122-inkling-uncensored-ad-q4k/README.md)).
- **Smoke only**: one 33-token prompt, two turns per arm, temperature 0, one run per arm. No long
  fill, no retrieval, no refusal check, no coding suite, no `models.toml` entry. `llama-bench` on the fork (q8_0/q8_0): tg128 50.1 / 45.5 / 26.2 tok/s at depth 0 / 65,536 / 196,608 (upstream b12633 f16 depth 0: 26.7).
- **Uncensored, unmeasured**: the measured file is AtomicChat's uncensored AD-Q4_K; the third-party
  refusal and quality numbers in the survey below were not reproduced here.
- **File: Abiray uncensored IQ4_NL since 2026-11-22** (13.90 GB, sha256 `e6680ab9…`, the OpenUncensored edit),
  replacing AtomicChat AD-Q4_K: decode 61.1 / 52.1 / 43.1 tok/s at depth 0 / 64K / 192K (AtomicChat 50.1 / 45.5 /
  26.2), 21,305 MiB at 262K, 0/8 keyword refusals, `smoke.py` 59.1 tok/s
  ([results](../../results/20261122-inkling-abiray-iq4nl/README.md)). Its IQ4_NL experts also load in `maya-ik2`.
  The AtomicChat file and its mmproj were deleted on 2026-11-22 (user confirmed); sha256 kept in the
  [earlier results](../../results/20261122-inkling-uncensored-ad-q4k/README.md).
- **Next**: the DSpark drafter loads on the port once rocBLAS gets its gfx1100 device pack, but decodes
  4-17% slower, so it stays out of the profile; n-gram speculation on the port is untested. Ranked path in
  [Engine and variant review](#engine-and-variant-review-2026-11-22-second-pass).
- **Decision**: the port profile is the setup in use since 2026-11-23 and the launcher's no-alias
  fallback; no setup is recommended ([`DECISIONS.md`](../DECISIONS.md)). Wiring history and the former
  park triggers stay in [Status](#status-parked-2026-11-22-resume-triggers) and [History](../archive/inkling-2026.md#history).
- **Strata became an option (desk review, not installed)**: v0.2.19 ships `strata-inkling` 0.1.65
  and three SQ packs, of which **SQ-20 is 18.02 GiB "for 24 GiB+ GPUs"**. It would fit this card with
  little room left for KV, no latency number exists for gfx1100, and no Flash-Next or Inkling set is
  installed here ([review](strata-qwen-flash-next.md#review-2026-11-22-v0218-and-v0219)).
- **Inkling-2-Small**: still not a candidate: 594B total / 17B active, smallest GGUF ~150 GB
  (peasantsmith) against ~55 GiB of VRAM + RAM.
- **Next session**: [resume checklist](../archive/inkling-2026.md#resume-checklist).

## Quant survey (2026-11-22)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#quant-survey-2026-11-22).

## Model facts

Source: [`thinkingmachines/Inkling-2-Mini`](https://huggingface.co/thinkingmachines/Inkling-2-Mini) card and
`config.json` (read 2026-11-20).

- 26.2B total, 3.4B active (5.4B effective per token), 128 experts with 8 active, no shared expert. Text and
  image input. Apache-2.0. Released 2026-11-20.
- Looped transformer: 24 layers of weights; layers 6-17 run 3 passes (`loop_config`), so 48 layer applications
  per token. Compute per token is higher than the active parameter count suggests.
- Attention: 4 global layers (5, 11, 17, 23); the other 20 are local with `sliding_window_size` 1024.
  `num_key_value_heads` 8, `head_dim` 128.
- Native context 1,048,576 (`model_max_length`). Checkpoint: NVFP4 experts in layers 0-19, MXFP8 in 20-23.
- MTP head in the checkpoint (`mtp_config`, 3 layers); Unsloth also ships a `dspark` drafter. Neither checked.
- Card warnings: may get stuck in long reasoning loops (limit output tokens); `reasoning_effort` minimum does
  not fully disable reasoning; weaker in long multi-turn conversations.
- Sampling (Unsloth guide, from the vendor's generation config): `temp 1.0, top-p 1.0, top-k 0, min-p 0.0`.
  Check the vendor card again before configuring (AGENTS.md rule). The smoke runs used greedy on purpose.
- Unbound v2.1 card (re-read 2026-11-25): "Recommended settings: thinking on, `--temp 0.6 --top-p 0.95`, and a
  thinking cap"; "No DRY or other repetition samplers". `262k-nib` follows it since 2026-11-25.
- **Reasoning loop observed (2026-11-25, `262k-nib` at temp 1.0, top-k 256, MTP on)**: one Gentle Shell turn at
  ~65K context spent the harness's `max_tokens` 32,768 (135 s, 242 tok/s) on thinking that cycled through the
  same 6 paragraphs 61 times (381 paragraphs, 19 unique) and returned `finish_reason: length` with no tool call.
  Nib `2e16cf0` samples only temperature/top-k/top-p/min-p (`src/server.cpp` `SampleParams`), has no thinking
  cap and silently ignores `presence_penalty`. **Repeated at the card's temp 0.6 / top-p 0.95** (11:27, same task
  resumed in a new session, ~67K context): 32,768 tokens in 145 s, 402 paragraphs, 41 unique, a ~4-paragraph cycle
  ×27. Both loops circle the same unresolved premise conflict in the task (which machine owns a refresh token,
  docs vs. files), so the trigger looks task-driven and the card sampling does not prevent it. Engine, MTP or
  model still not separated. Both ran at effort 0.7: the Gentle Shell `local-262k` entry has
  `supportsReasoningEffort: false`, so it sends no effort and Nib defaults to medium ([`ENGINES.md`](../ENGINES.md)).
  The vendor names lower effort, not lower temperature, as the lever ([sources](../SOURCES-upstream.md)); below
  0.7 is untested here. Since 2026-11-25 `262k-nib` caps thinking at the card's 4,096 tokens with a local Nib
  patch ([`results/20261125-nib-reasoning-budget/`](../../results/20261125-nib-reasoning-budget/README.md)).
- **Nib `bdc9307` (2026-11-25) is not adopted**: its exact GPU sampler makes the vendor sampling fast at `top_k 0`
  (113-157 tok/s, was ~31) with text-identical greedy output and GSM8K 187/192, but it segfaults in
  `hipGraphInstantiate` on 3 of 9 `serve` starts in the A/B run and 2 of 10 in the retest (0/15 on `2e16cf0`), in
  `bench`, and in `serve` without `--mtp`; the installed engine stays `2e16cf0` ([results](../../results/20261125-nib-bdc9307/README.md)).

## KV and fit arithmetic

Every loop pass keeps its own KV ("Each pass keeps its own KV and convolution cache", ggml-org card), so the
growing KV comes from 8 global applications (layer 5 once, 11 and 17 three times each, 23 once):
8 x 2 x 8 heads x 128 = 16,384 values per token, 32 KiB/token at `f16`. The 40 local applications hold
about 240 MiB at `f16` regardless of context.

| KV (K/V) | 262K | 512K | 1M |
|---|---|---|---|
| f16 | 8 GiB | 16 GiB | 32 GiB |
| q8_0/q8_0 | 4.25 GiB | 8.5 GiB | 17 GiB |
| q8_0/q5_1 (repo default) | 3.6 GiB (**measured 3,803 MiB**, 2026-11-22) | 7.25 GiB | 14.5 GiB |
| q4_0/q4_0 (discarded, [DECISIONS](../DECISIONS.md) 2026-09-24) | 2.25 GiB | 4.5 GiB | 9 GiB |

Fit = file + KV + compute buffer against about 23 GiB usable. The compute buffer is where the
2026-11-20 estimate was wrong: it assumed ~1.5 GiB, and upstream b12633 needs **12,765 MiB** at 262K
for the dense relative-bias mask, while the GodGMN fork stays near a conventional size.

- **262K, `q8_0`/`q5_1`, upstream**: does not fit. 15,279 (file) + 3,810 (KV) + 12,765 (compute) =
  31,855 MiB.
- **262K, `q8_0`/`q8_0` or `q8_0`/`q5_1`, GodGMN fork**: fits, 22,423 / 21,750 MiB measured.
- **512K / 1M, any engine**: needs a ≤12.7 GiB file plus `q4_0` KV or better; not attempted, and the
  fork's `q4_0` figure is only its author's.
- Mixed K/V pairs need a HIP build with `GGML_CUDA_FA_QUANTS` ([ENGINES.md](../ENGINES.md)); on the
  fork the pair `q8_0`/`q5_1` is compiled but not covered by its own test cases.

## GGUF formats and engine support

| File | `general.architecture` (`block_count`) | `*exps.scale` tensors | Loads on |
|---|---|---|---|
| AtomicChat Uncensored AD-Q4_K (**measured**) | `inkling2_loop` (24) | 0 | upstream b12591+; measured on b12633 |
| nokeepai Unbound v2, yanauto/kelsey1337 heretic, mudler APEX, abenzerps GSQ-RCO | `inkling2_loop` (24) | 0 | upstream, by header; not run |
| ggml-org IQ4_NL | `inkling2_loop` (24) | 0 | upstream |
| Unsloth UD-Q4_K_XL (root and `Shard_Rewrite/`) | `inkling2` (48) | 40 | Unsloth fork only |
| Kujira CHiPS UD-Q4_K_XL | not recorded | 40, NVFP4 | nowhere here: NVFP4 weights |
| Harsha001 ROCmFPX | `inkling2` (48), custom type 100 | 169 `.scale` | that fork only |

- Upstream support: [PR #32694](https://github.com/ggml-org/llama.cpp/pull/32694), merged 2026-11-20
  22:01 UTC (`29b52d3`); first release b12591. [#32704](https://github.com/ggml-org/llama.cpp/pull/32704)
  (re-share the loop pass slots after the per-expert scale pass) merged 2026-11-21 and is in b12633,
  so the scale-tensor question is settled upstream; the files that carry them still need a layout the
  upstream loader accepts, which was not retested here.
- `inkling2_loop` files need no patch, which is why the chosen file runs on stock b12633 at all.
- Open: NVFP4 kernels on HIP/gfx1100 (RDNA3 has no FP4 hardware) — untouched by this run, and the
  reason the NVFP4-backed quants stay unusable.

## Comparison plan (open)

Superseded the same day by the ranked path in
[Engine and variant review](#engine-and-variant-review-2026-11-22-second-pass).

## Engine and variant review (2026-11-22, second pass)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#engine-and-variant-review-2026-11-22-second-pass).

### Hugging Face survey (2026-11-23)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#hugging-face-survey-2026-11-23).

### Engine round (2026-11-27)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#engine-round-2026-11-27).

### Hugging Face re-survey (2026-11-27)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#hugging-face-re-survey-2026-11-27).

### Engine x quant compatibility (2026-11-30)

Read from each engine's own source on 2026-11-30 (read-only). "Native" means the tensor type reaches that engine's
GPU expert kernels instead of a decode-to-FP16 step. `nib` is the `9c32475` checkout (its `main` had moved to
`80d96d0`, five prefill commits, not re-read); `maya-ik2` is `~/IA/Motores/src/project-maya-v1.1.86`; `tintero` is
the `v0.2.1` checkout, whose `src/ik2` descends from GodGMN's `hip-port` (`f472e94`).

| Engine (checkout) | Expert types its GPU kernels take natively | Uniform across gate/up/down | Dense weights | KV |
|---|---|---|---|---|
| `nib` `9c32475` | NVFP4, Q8_0 and the GSQ-RCO IQ set its IQ kernels instantiate: Q2_0, IQ4_NL, IQ1_S, IQ1_M, IQ2_XXS, IQ2_XS, IQ2_S, IQ3_XXS, IQ3_S. K-quant experts and anything else outside that set are refused at load (`unsupported MoE expert quant pair`) | NVFP4 and Q8_0 need gate_up and down of that one type; a pair of IQ types may differ per tensor | Q8_0, BF16, Q4_K, Q5_K, Q6_K and IQ4_XS are repacked to Q8_0; any other dense type is refused | q8_0, q4_1, q4_0; the sparse path caps `-c` at 263,680 tokens, dense attention goes above it |
| `maya-ik2` `v1.1.86` | On the RDNA3 expert path NVFP4 and Q8_0, plus IQ2_XXS, IQ2_XS, IQ1_S and IQ1_M (the Inkling-2-Small types). Its other decodable types (every K-quant, IQ4_NL, IQ3_S) run on the generic per-block expert kernels, not the matrix cores; Q2_0 is refused at load | NVFP4/Q8_0: gate = up = down; with an IQ type gate and up match and down may be its own | decoded to FP16 | f16, fp8 |
| `tintero` `v0.2.1`, and the `hip-port` `f472e94` it descends from | NVFP4, IQ4_NL, Q8_0; Q5_K, Q6_K, IQ3_XXS and IQ4_XS are also decoded, every other type (Q4_K, IQ2_*, IQ1_*, Q2_0) is refused at load | gate = up = down for the tile path (`IK2_PREFILL_WMMA`); the generic decode kernels take gate and up types separately | decoded to FP16 | `f472e94`: f16, fp8, fp8-global, fp4-global; `v0.2.1` adds fp4 |

Where each cell comes from: `nib` — `src/gguf_loader.cpp:871-878` (expert pair gate), `include/iq_types.h:16-48`
(type set), `src/gguf_loader.cpp:128-141` (the dense types it repacks to Q8_0), `src/engine.cpp:207-222` with
`include/sparse_global.h:52-56` (263,680-token sparse cap), `include/inkling_engine.h:162-166` (KV). `maya-ik2` —
`src/ik2/ik2_rdna.inc:540-573` (expert gate and the kernel's type switch), `src/ik2/ik2_kernels.cu:8521-8534`
(the block types its loader accepts and its generic kernels decode), `src/ik2/ik2_main.cu:9222-9226` (`IK2_KV`). `tintero` —
`src/ik2/ik2_rdna3.hip:1170-1178` (expert GEMM dispatch), `src/ik2/ik2_prefill.cu:877` (tile gate, same three
types), `src/ik2/ik2_main.cu:1430` (load gate: a type outside the block list is refused) and `src/ik2/ik2_main.cu:920-933`
(`IK2_KV`); in `hip-port` `f472e94` the same are `src/ik2/ik2_rdna3.hip:439-445`, `src/ik2/ik2_main.cu:3229` and
`src/ik2/ik2_main.cu:4430-4438`. `maya-ik2`'s generic expert path is `src/ik2/ik2_kernels.cu:8707-8714` with the
block types of `src/ik2/ik2_kernels.cu:8521-8534`.

Consequence: a standard K-quant file — Unsloth `UD-Q4_K_*`, nokeepai or bartowski `Q4_K_M` — reaches no engine's
fast expert path here: `nib` refuses the pair at load, `tintero` refuses `Q4_K` at load (`type Q4_K not decoded here`),
and `maya-ik2` runs those experts on its generic per-block kernels instead of the RDNA3 matrix cores. nokeepai
Unbound v3.1 `Q4_K_M` (17.78 GB, sha256 `8234fa1a…`, downloaded 2026-11-30) is therefore not usable as an
uncensored drop-in here ([sources](../SOURCES-upstream.md#inkling-engines-and-files-2026-11-30)). The
2026-11-30 scout summary said `maya-ik2` also ran IQ4_NL experts natively; at `v1.1.86` its RDNA3 kernel has no
IQ4_NL instantiation, so that part is corrected here and stays unverified for this engine.

### Round note (2026-11-30)

- **The user switched to Unbound v3.1 on 2026-11-30**: `262k-nib` now runs the Nib-Pack with the 120 v3.1 attention
  tensors grafted from Abiray's GSQ-RCO IQ3_S, on nib `80d96d0` (`v0.4.1` code) with `--ubatch 1024` and `top_p 1.0`.
  Faster at 33K and beyond than both the published Abiray file and the v2.1 graft, level with the v2.1 graft at
  7.8K; numbers, caveats and rollback in the
  [round](../../results/20261129-inkling-engines/README.md#unbound-v31-gsq-rco-abiray-on-nib-80d96d0-2026-11-30),
  which supersedes the earlier 2026-11-30 call to keep optimizing the base model.

### Next round plan (2026-11-29)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#next-round-plan-2026-11-29).

## Status: parked (2026-11-22, resume triggers)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#status-parked-2026-11-22-resume-triggers).
