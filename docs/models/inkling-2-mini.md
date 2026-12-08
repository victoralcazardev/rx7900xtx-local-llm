# Inkling-2-Mini (Thinking Machines): rollback setup on Nib

> **Rollback setup since 2026-12-06** (launcher default 2026-12-01 to 2026-12-06): `inkling2-mini-huihui-nib` / `262k-nib` — official
> `huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF` `GSQ-RCO/Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf`
> (sha256 `2c687e58…`, 11.43 GB, layers 8–12 non-expert ablated) on **Nib `1b74907` + PR #20 + thinking-cap patch**
> (`--ubatch 1024`, `--sparse-pages 224`, `q8_0` KV, vision ON: **16.60 GiB app / ~6.9 GiB free**, 114.1 / 109.7 / 97.5 /
> 98.0 tok/s at 7.8K–259K, GSM8K 47/48, needles 16/16; [round](../../results/20261201-huihui-gsqrco-tintero-nib/README.md)).
>
> **Only Inkling alias since 2026-12-08**: `inkling2-mini-huihui-nib`. `inkling2-mini-unbound-nib` (NVFP4-Mixed + Unbound
> v3.1 attention) and `inkling2-mini-unc-q8d` with its `maya` profiles `262k-maya` / `315k-maya` left `models.toml`, so
> the family's maximum context is 262,144. Their record — the `maya-ik2` port, the GodGMN fork, the quant and engine
> surveys — is in [`../archive/inkling-2026.md`](../archive/inkling-2026.md). See [`STATUS.md`](../STATUS.md).

Durable lessons, one line each:

- **The engine, not the KV type, decides whether 262K fits**: upstream materializes the dense relative-bias
  mask (12,765 MiB of compute buffer, 3.4x the KV) and fails; Nib's sparse pages hold 262K at 97-98 tok/s.
- **A standard K-quant file reaches no engine's fast expert path here**: an uncensored alias costs a re-type
  or an attention graft before it runs, and that edited file is the fragile part.
- **GSM8K and needles are not the coding suite**: the 6-task suite and a 240K retrieval set were never run
  on this model ([`STATUS.md`](../STATUS.md)).

## Current state (2026-11-22, wired on the GodGMN fork)

Moved to [`../archive/inkling-2026.md`](../archive/inkling-2026.md#current-state-2026-11-22-wired-on-the-godgmn-fork).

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

Moved to [`../archive/inkling-2026.md`](../archive/inkling-2026.md#gguf-formats-and-engine-support).

## Comparison plan (open)

Superseded in 2026-11 by the ranked path in
[`../archive/inkling-2026.md#ranked-path`](../archive/inkling-2026.md#ranked-path). What stays open on the
rollback setup: the 6-task coding suite and a 240K retrieval set — GSM8K 47/48 and 16/16 needles are not that
gate ([`STATUS.md`](../STATUS.md)).

## Engine and variant review (2026-11-22, second pass)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#engine-and-variant-review-2026-11-22-second-pass).

### Hugging Face survey (2026-11-23)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#hugging-face-survey-2026-11-23).

### Engine round (2026-11-27)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#engine-round-2026-11-27).

### Hugging Face re-survey (2026-11-27)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#hugging-face-re-survey-2026-11-27).

### Engine x quant compatibility (2026-11-30)

Moved to [`../archive/inkling-2026.md`](../archive/inkling-2026.md#engine-x-quant-compatibility-2026-11-30).

### Round note (2026-11-30)

Moved to [`../archive/inkling-2026.md`](../archive/inkling-2026.md#round-note-2026-11-30).

### Next round plan (2026-11-29)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#next-round-plan-2026-11-29).

## Status: parked (2026-11-22, resume triggers)

Archived in [`docs/archive/inkling-2026.md`](../archive/inkling-2026.md#status-parked-2026-11-22-resume-triggers).
