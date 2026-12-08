# Hardware ceilings at 272 W: measured baseline and per-setup efficiency

Sole owner of this card's measured limits at the 272 W cap and of each setup's share of them.
Conditions and raw data:
[`results/20261202-hw-ceilings-272w/`](../../results/20261202-hw-ceilings-272w/README.md).

## Current conclusion

- **Read-only VRAM bandwidth is 902.3 GB/s at 1 GiB** (94% of the 960 GB/s spec): the denominator of
  every decode ceiling below.
- **The ceiling is a bandwidth-only upper bound, not reachable headroom.** It ignores dequantization,
  attention compute, drafter/verify sync and launches. Best engines reach about 55-86% of bandwidth
  at batch 1 ([reference](#reference-what-engines-reach-at-batch-1)), so the gap below is mostly
  those costs, not idle engine capacity.
- **Nib is at or near that state of the art**: 51.0-73.6% for `inkling2-mini-huihui-nib` (IQ3_S) and
  77.8-120.7% for `inkling2-mini-unbound-nib` (NVFP4) at 259K; maya (`inkling2-mini-unc-q8d`, the
  fallback) is at 33.7-46.7% at 131K. Remaining headroom is in per-quant kernels (IQ3_S, Q4), an
  engine change, not a flag.
- **The Unbound conservative bound over-counts**: `inkling2-mini-unbound-nib` decodes 116.4 tok/s
  against a conservative 96.4 (120.7%), because the byte model ignores Nib's page-sparse KV; read
  that row as a range.
- **Prefill reaches 28-38% of the weights-only FP16 ceiling** (10,852 tok/s) on the Nib Inkling
  setups and 12-32% on maya.
- **Qwen3.8-27B has no valid efficiency number**: it is parked until Qwen4, and its profile mixed an
  empty-context acceptance with a 64K essay run ([why](#parked-qwen38-27b-profile)).
- **HIP graph replay saves nothing for empty kernels** (2.54 µs direct and replay). No setup has a
  measured `kernels_per_step`, so the dispatch floor is not checked yet.
- **Every bound ratio stays below 2.0** (1.00-1.83), so each setup publishes a ceiling range and a
  "% of ceiling" range; above 2.0 a single % is forbidden.
- **The 32 MiB read is launch-bound** (798.9 GB/s, ~42 µs kernel): no Infinity Cache bandwidth is
  measured, so the optimistic Inkling bound treats the loop's two extra passes as free.

## Hardware baseline

| Metric | Size | Value | Convention |
|---|---:|---:|---|
| Read-only bandwidth | 1 GiB | **902.3 GB/s** | `N / t` |
| Read-only bandwidth | 512 MiB | 894.0 GB/s | `N / t` |
| Read-only bandwidth | 32 MiB | 798.9 GB/s | `N / t`, launch-bound |
| D2D copy | 1 GiB / 512 MiB | 776.2 / 789.3 GB/s | `2N / t` |
| FP16 GEMM | `4096^3` / `8192^3` | 106.3 / **117.2** TFLOPS | `2n^3 / t`, f32 compute |
| BF16 GEMM | `4096^3` / `8192^3` | 97.7 / 115.9 TFLOPS | same |
| Dispatch, direct | 1,000 empty kernels | 2.54 µs/kernel | median |
| Dispatch, HIP graph replay | 1,000 empty kernels | 2.54 µs/kernel | median |

## Traffic conventions

- A read is `N / t`, one pass over the bytes; a copy is `2N / t`, read plus write; a GEMM is
  `2n^3 / t`, prefill only.
- VRAM and file sizes stay binary (MiB/GiB); bandwidth, bytes per step and model sizes are decimal
  (GB/s, GB), per [`STYLE.md`](../STYLE.md).
- Reps: warm-up, then the median of 20 (bandwidth), 15 (GEMM) and 11 (dispatch) timed runs.

## Ceiling model

Decode bytes per step are the main weights (dense + output head + routed experts × expected union
`1 - (1 - top_k/n_experts)^T` for the `T` verified tokens), the KV read at that depth, the drafter
and — conservative bound only — the loop's extra passes; step time is that sum over 902.3 GB/s,
tok/s is tokens per step over step time, and prefill is `prefill_tflops / (2 × active_params)`.
Formulas, the optimistic loop case and the optional dispatch floor:
[`scripts/ceiling.py`](../../scripts/ceiling.py) (docstring, `schema_version: 1`).

## Decode: ceiling vs. actual

From `python3 scripts/ceiling.py results/20261202-hw-ceilings-272w/raw/profiles/*.json`; the
byte split per profile is in
[`raw/profiles/*.json`](../../results/20261202-hw-ceilings-272w/raw/profiles/).

The `inkling2-mini-unbound-nib` and `inkling2-mini-unc-q8d` rows in both tables are kept as measured evidence, not as
setups to launch: those aliases were removed, with their `models.toml` entries, on 2026-12-08 and their record is in
[`archive/inkling-2026.md`](../archive/inkling-2026.md).

| Setup | Depth | Ceiling tok/s `[cons, opt]` | Actual tok/s | % of ceiling |
|---|---:|---:|---:|---:|
| `inkling2-mini-huihui-nib` | 7,800 | [220.8, 392.8] | 114.1 | 29.0-51.7 |
| `inkling2-mini-huihui-nib` | 33,400 | [161.0, 277.4] | 109.7 | 39.5-68.1 |
| `inkling2-mini-huihui-nib` | 138,000 | [139.8, 217.9] | 97.5 | 44.7-69.7 |
| `inkling2-mini-huihui-nib` | 258,790 | [133.2, 192.3] | 98.0 | 51.0-73.6 |
| `inkling2-mini-unbound-nib` | 7,800 | [142.8, 261.8] | 121.2 | 46.3-84.9 |
| `inkling2-mini-unbound-nib` | 33,400 | [105.7, 189.4] | 115.9 | 61.2-109.6 |
| `inkling2-mini-unbound-nib` | 138,000 | [96.6, 160.3] | 115.6 | 72.1-119.7 |
| `inkling2-mini-unbound-nib` | 258,790 | [96.4, 149.7] | 116.4 | 77.8-120.7 |
| `inkling2-mini-unc-q8d` | 512 | [227.2, 396.0] | 106.1 | 26.8-46.7 |
| `inkling2-mini-unc-q8d` | 8,192 | [220.2, 375.3] | 98.2 | 26.2-44.6 |
| `inkling2-mini-unc-q8d` | 32,768 | [200.5, 321.5] | 90.0 | 28.0-44.9 |
| `inkling2-mini-unc-q8d` | 131,072 | [147.6, 204.3] | 68.9 | 33.7-46.7 |
| `inkling2-mini-unc-q8d` | 262,144 | [109.3, 137.4] | 53.6 | 39.0-49.0 |

Actuals: Nib rows
[`20261201-huihui-gsqrco-tintero-nib`](../../results/20261201-huihui-gsqrco-tintero-nib/README.md),
`maya-ik2` [`20261123-inkling-round`](../../results/20261123-inkling-round/README.md).

## Prefill: ceiling vs. actual

| Setup | Depth | Ceiling tok/s | Actual pp tok/s | % of ceiling |
|---|---:|---:|---:|---:|
| `inkling2-mini-huihui-nib` | 7,800-258,790 | 10,852 | 3,058-3,600 | 28.2-33.2 |
| `inkling2-mini-unbound-nib` | 7,800-258,790 | 10,852 | 3,391-4,150 | 31.2-38.2 |
| `inkling2-mini-unc-q8d` | 512-262,144 | 10,852 | 1,298-3,429 | 12.0-31.6 |

## Assumptions

- DSpark tokens per step (2.16 at 259K) borrowed from
  [`20261129-inkling-engines`](../../results/20261129-inkling-engines/README.md) at temperature 0.6;
  Huihui samples at 1.0, so acceptance can differ.
- The loop uses per-layer uniform bytes: layers 6-17 of 24 run 3 passes
  ([`inkling-2-mini.md`](../models/inkling-2-mini.md)).
- Full KV is counted per token; Nib's page-sparse path reads less.
- Prefill uses MFU 1.0, weights only.

## Parked Qwen3.8-27B profile

[`huihui-iq3s-mtp.json`](../../results/20261202-hw-ceilings-272w/raw/profiles/huihui-iq3s-mtp.json)
stays in the result as raw evidence, but its 29.8% is withdrawn: the 3.16 tokens per step come from an
empty-context probe ([`speculative.md`](speculative.md)) while the 50.6 tok/s is a 64K essay run with
unknown acceptance, and the copy task of that same run reached 166.8 tok/s, at its ceiling. The 27B
is parked until Qwen4 ([`DECISIONS.md`](../DECISIONS.md)).

## Reference: what engines reach at batch 1

| Engine, hardware, model | Share of bandwidth | Source |
|---|---:|---|
| TensorRT-LLM, 2xH100 / 4xA100, MPT-7B and Llama2-70B, 512-token prompts | 60% / 55% MBU | [Databricks, 2023-10-12](https://www.databricks.com/blog/llm-inference-performance-engineering-best-practices) |
| llama.cpp ROCm, one RX 7900 XTX, Qwen3.8-27B Q4_K_XL, empty context | 632.5 GB/s = 65.9% of 960 (70% of our 902.3) | [llama.cpp #28863, 2026-09-13](https://github.com/ggml-org/llama.cpp/issues/28863) |
| same, Qwen2.5-7B Q8_0 | 776.4 GB/s = 80.9% of 960 (86% of 902.3) | same issue |
| same card, per-layer GEMVs vs. the lm_head GEMV | ~724 GB/s (75%) vs. 935 GB/s (97.4%) | same issue, comment of 2026-11-19 |

MBU is achieved bandwidth (weights + KV per token / time per token) over peak, the same quantity as
this page's actual over ceiling without a drafter. The quant changes it more than model size does
(Q4_K vs. Q8_0 above), which is why IQ3_S rows sit lower than NVFP4 rows here.

## Wide bounds

`scripts/ceiling.py` flags `WIDE_BOUND` and sets `bound_ratio` per row; when optimistic over
conservative exceeds 2.0 a setup gets only its range, never a single "% of ceiling". No setup
crosses 2.0 today.

## Re-run

After a ROCm, rocBLAS or kernel-driver major version, re-run
`results/20261202-hw-ceilings-272w/raw/run.sh` (or the `${ROCM_PATH}`-aware copy in
`results/20261207-hw-ceilings-272w-rocm102/raw/run.sh`) into a new dated result folder and update this page before trusting a comparison
(procedure: [`../sop/optimize-setup.md`](../sop/optimize-setup.md)).

- **2026-12-07 (ROCm 10.2.0 / HIP 7.17.26434, 272 W):** re-measured in
  [`results/20261207-hw-ceilings-272w-rocm102/`](../../results/20261207-hw-ceilings-272w-rocm102/README.md).
  Read-only 1 GiB bandwidth **902.0 GB/s** (-0.03% vs. 902.3), FP16 `8192^3` **116.5 TFLOPS** (-0.6% vs. 117.2),
  BF16 `8192^3` **118.2 TFLOPS** (+2.0% vs. 115.9), D2D 1 GiB **792.9 GB/s** (+2.2%), dispatch **2.52 µs** (-0.8%).
  Ceilings are unchanged within noise; existing denominators remain valid.
