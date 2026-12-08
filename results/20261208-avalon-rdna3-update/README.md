# Qwen4-35B-A3B on Avalon `bd30fae5f` (ROCm 10.2.0) — Fail-Fast A-B-A Update

**Date:** 2026-12-08
**Hardware:** AMD Radeon RX 7900 XTX 24 GB (`gfx1100`), 272 W power cap (`power1_cap=272000000`), Linux ROCm 10.2.0 (`therock-dist-linux-gfx110X-all-10.2.0.tar.gz`, HIP `7.17.26434-0000000`, AMD clang 24 `bdc35841c9`).
**Engines:**
- Control (`A1`, `A2`): `freriadoc/Avalon` `2526ed9b4` (build 12442, ROCm 10.2.0, HIP-only).
- Candidate (`B1` default, `B2` opt-in GDN): `freriadoc/Avalon` `bd30fae5f` (build 12446, ROCm 10.2.0, HIP-only; `FLASH_ATTN_EXT` 22/22 PASS, `GATED_DELTA_NET` 98/98 PASS in both default and `GGML_CUDA_GDN_C64=1 GGML_CUDA_GDN_F16=1 GGML_CUDA_GDN_O16=1` modes). Commits added over `2526ed9b4`: `09af32eb0` (opt-in 64-token FP16 chunked GDN), `e9062da17` (128-token slack for `-b/-ub >= 4096`), `c06045752` (RDNA3 GDN prompt gate-product fusion), `bd30fae5f` (fused indexer top-k early stop).
**Model:** `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` MTP 2026-12-07 (`e45bb952`, sha256 `8c10000e...`) + ISTA `Qwen4-35B-A3B-ngram-Q8_0.gguf`.
**Runner:** [`raw/run_aba.sh`](raw/run_aba.sh) under `systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh`.

## Decision

- **Adopt `avalon-bd30fae5f` (ROCm 10.2.0, default env) as the new `avalon` engine** (`avalon-2526ed9b4` stays on disk as rollback).
  - Beats both bracketing `2526ed9b4` controls (`A1`, `A2`) in **every single cell** (all 8 metrics across 33K/259K prose & code, prefill & decode): **+8.39% / +3.30% prose pp**, **+4.30% / +5.13% prose tg**, **+5.74% / +1.61% code pp**, **+8.85% / +2.46% code tg** (**+4.97%** mean across all 8 cells, **+1.61%** minimum).
  - Bit-identical greedy `fib(n)` parity (`len=174`, `A1 == B1 == B2 == A2`), **0/8** loops, **16/16** needles (2K–240K, 28/28 MTP accepted at 240K), peak VRAM `21,127 MiB` (`3,433 MiB` free), `majflt` delta `+178`.
- **Reject opt-in `GGML_CUDA_GDN_C64=1 GGML_CUDA_GDN_F16=1 GGML_CUDA_GDN_O16=1` (`B2`)**: adds prefill on code (`4,753 / 4,332` pp) but regresses code decode (`-11.36%` at 33K, `-4.13%` at 259K) and trails `B1` on 259K prose decode (`116.45` vs. `121.72` tok/s).

## 1. A-B1-B2-A Scorecard (`-b 4096 -ub 4096`, `n=2`, `--cache-ram 6144`, `q8_0/q8_0`, 2 reps after discarded warmup)

Base flags: `-c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics --temp 1.0 --top-k 20 --min-p 0.0 --cache-ram 6144 -b 4096 -ub 4096 --spec-type draft-mtp --spec-draft-n-max 2`. Depths: `32,979` / `259,042` tokens (prose) and `33,002` / `259,065` tokens (code).

| Arm | Prose 33K pp / tg | Prose 259K pp / tg | Code 33K pp / tg | Code 259K pp / tg | Greedy parity | Loops | Peak / Free VRAM (MiB) | Desktop (MiB) | `majflt` delta |
|---|---:|---:|---:|---:|---|---:|---:|---:|---:|
| `A1` (`2526ed9b4`) | 4,322.9 / 125.85 | 4,097.8 / 118.31 | 4,067.3 / 145.61 | 4,126.5 / 123.93 | ref (174 chars) | 0 | 21,137 / 3,423 | 1,066 | +4,630 |
| **`B1` (`bd30fae5f` default)** | **4,778.4 / 130.56** | **4,267.7 / 121.72** | **4,521.9 / 168.29** | **4,169.7 / 127.63** | **exact** | **0** | **21,127 / 3,433** | 1,048 | **+178** |
| `B2` (`bd30fae5f` `GDN C64/F16/O16`) | 4,813.5 / 136.91 | 4,262.6 / 116.45 | 4,753.4 / 137.04 | 4,331.9 / 119.42 | exact | 0 | 21,078 / 3,482 | 1,141 | +30 |
| `A2` (`2526ed9b4`) | 4,494.3 / 124.51 | 4,164.6 / 113.24 | 4,485.9 / 163.60 | 4,080.5 / 125.20 | exact | 0 | 21,204 / 3,356 | 1,116 | +34 |
| **Delta `B1` vs. mean(`A1`, `A2`)** | **+8.39% / +4.30%** | **+3.30% / +5.13%** | **+5.74% / +8.85%** | **+1.61% / +2.46%** | — | 0 | **-44 / +44** | — | — |
| Delta `B2` vs. mean(`A1`, `A2`) | +9.18% / +9.37% | +3.18% / +0.58% | +11.15% / **-11.36%** | +5.57% / **-4.13%** | — | 0 | -93 / +93 | — | — |

## 2. Needles Gate on Winner (`B1`, `bd30fae5f` default)

- **Needles (`needles_check.py`, 2K / 30K / 120K / 240K):** **16/16** (4/4 at every depth; 28/28 MTP draft tokens accepted at 240K; `wall_s`: `0.9 / 7.0 / 25.5 / 53.3 s`; peak VRAM `21,148 MiB`, `3,412 MiB` free at `1,112 MiB` desktop).
- Raw artifacts: [`raw/aba/`](raw/aba/) and [`raw/conditions.txt`](raw/conditions.txt).
