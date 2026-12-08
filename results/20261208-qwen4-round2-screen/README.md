# 2026-12-08: Qwen4 Round 2 Screen — Abliterated 4-bit WMMA Desk Audit & Project Maya `v1.2.8` Fail-Fast Probe

**Date:** 2026-12-08
**Hardware:** AMD Radeon RX 7900 XTX 24 GB (`gfx1100`, 96 CUs), 272 W power cap (`power1_cap=272000000`), Linux ROCm 10.2.0 (`7.17.26434`).
**Baseline:** `freriadoc/Avalon` `bd30fae5f` on `SC117 IQ3_XXS` MTP 2026-12-07 (`4,778.4 pp / 130.56 tg` prose at 33K; `4,267.7 pp / 121.72 tg` at 259K).

## Verdicts

1. **Abliterated 4-bit WMMA candidates (`moe-f16.cu` desk check): 0 eligible, downloads skipped.**
   - Checked `moe-f16.cu:822-833` in local Avalon `bd30fae5f`: `gu_ok` covers `IQ2_S/IQ3_K/IQ3_KS/IQ4_NL/IQ4_XS/IQ4_K/IQ5_K/IQ6_K`, while `d_ok` covers **only `IQ4_NL`, `Q2_0`, `IQ4_K`, `IQ5_K`, `IQ6_K`** (`IQ4_XS`, `Q4_K`, `Q5_K`, `Q6_K`, `IQ3_S` are not supported for down-proj).
   - HF search (`Qwen4-35B-A3B Avalon`): only base `freriadoc/Qwen4-35B-A3B-Avalon-GGUF` exists; **no abliterated Avalon-format quant** exists as of 2026-12-08.
   - HTTP Range GGUF header inspection (zero full download):
     - `DefaultDF/Qwen4-35B-A3B-heretic-uncensored-i1-IQ4_XS-multilingual-fix-GGUF` (`29.75 GiB`, sha `8b28bf2b…`): `gate/up = IQ4_XS (40)`, **`down = IQ4_XS (40)`** → **0/40 layers** hit `moe-f16.cu`. Skipped.
     - `Qwara/Qwen4-35B-A3B-Unsloth-abliterated-GGUF` `UD-Q4_K_M` (`22.04 + 10.73 = 32.77 GiB`, sha `5df262e4…`): `gate/up = IQ4_XS (8) / Q4_K (24) / Q5_K (9)`, **`down = Q5_K (33) / Q6_K (8)`** → **0/40 layers** hit `moe-f16.cu`. Skipped.
     - `Qwara` `UD-IQ3_S` (`17.03 + 10.73 = 27.76 GiB`, sha `b06a1fae…`): `down = IQ3_S (8) / IQ4_XS (16) / Q4_K (17)` → **0/40 layers** hit `moe-f16.cu`. Skipped.
2. **`Niko1221/Strata` `v0.2.29` (2026-12-08) & `simplexai-labs/PolyStrata` `v0.2.20-poly.12` (2026-12-07): GPU skipped.**
   - Verified `Strata v0.2.29` `strata-feed.json`: `q4_lite` `hip-rx7900` remains **`0.1.76` (`v0.2.28`)** — `0.1.77` is NVIDIA CUDA-only.
   - `PolyStrata` has no release after `v0.2.20-poly.12` (`2026-12-07T02:58Z`).
3. **`mw00/project-maya` `v1.2.8` (`78a56599`, 2026-12-08T14:11Z, ROCm 10.2): built & early-stopped at 33K.**
   - Shipped `MAYA_Q4_GPU_MOE_WIDE` (for `IQ4_XS`/`IQ4_NL`/`Q5_K`/`Q6_K`/`Q8_0`) plus experimental `MAYA_Q4_GPU_SCALE` for GPUs with >80 CUs (our RX 7900 XTX has **96 CUs**).
   - Built `maya-qwen4moe` `v1.2.8` (`78a56599`, sha256 `a8b1f192…`) on ROCm 10.2.0 and ran a fail-fast 33K prose probe (`262,144` ctx, `--kv q8`, `--drafting mtp`, `SC117 IQ3_XXS`) via [`raw/run_maya_v128.py`](raw/run_maya_v128.py):

| Arm | `MAYA_Q4_GPU_SCALE` | Ready (s) | 33K pp (tok/s) | 33K tg (tok/s, reps) | Peak / Free VRAM (MiB) | Desktop (MiB) | vs. Avalon `bd30fae5f` (33K) |
|---|---|---:|---:|---:|---:|---:|---|
| `maya-v128-default` | `off` | 14.0 | 1,739.0 | 92.8 (`100.7, 84.9`) | 22,328 / 2,232 | 1,772 | -63.6% pp / -28.9% tg |
| `maya-v128-scale-on` | `on` | 66.0 | **2,181.2** (+25.4%) | **94.3** (`96.1, 92.5`) | 22,261 / 2,299 | 1,778 | **-54.4% pp / -27.8% tg** |

`MAYA_Q4_GPU_SCALE=on` boosts Maya's 33K prefill by +25.4% on 96-CU `gfx1100` (with +1.6% decode), but both arms still trail Avalon `bd30fae5f` (`4,778.4 pp / 130.56 tg`) by >54% prefill and >27% decode; 259K skipped per fail-fast rule. Raw artifacts: [`raw/`](raw/).
