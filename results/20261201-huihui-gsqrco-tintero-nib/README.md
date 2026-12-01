# Inkling-2-Mini engine & quant round (2026-12-01): Huihui GSQ-RCO IQ3_S, Tintero PR #60, Nib 1b74907 + PR #20

**What**: evaluated the newly released `huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF` (`GSQ-RCO/Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf`, rev `6d8e0e40`, sha256 `2c687e58494b6822d64a5b0a02b41e5e65a8e251aa6356f9122677cd8430c28a`, 11.43 GB), **Tintero PR #60** (`GodGMN/tintero` PR #60 `bd37e619` on `v0.3.0`), and **Nib `main` `1b74907` + PR #20 `a533343`** (prefill WMMA fragment-grid rebalance + `--sparse-meta q4` fix) + the local thinking-cap patch against the production `nib-80d96d0` baseline.

**Conditions**: RX 7900 XTX (24 GiB, `gfx1100`), 272 W power cap (`power1_cap = 272000000`), Arch generic HIP runtime (`libamdhip64.so.7.16.0-0000000`), `systemd-inhibit`, one server on `:4444`, same `results/20261129-inkling-engines/raw/depth_http.py` corpus (7.8K / 33K / 138K / 259K, 256 gen, median of 2).

## 1. Engine & quant speed sweep (same session, `temp=0.6`, `top_p=1.0`, `min_p=0.0`)

Nib arms add `top_k=256`, `--kv-type q8_0 --sparse-pages 224 --ubatch 1024`, DSpark (`mtp.safetensors`). Tintero PR #60 arms use DFlash2 (`IK2_DFLASH2_QUANT=q8`, `IK2_DFLASH2_SAMPLE=prob`, `IK2_PAGED_KV=1`, `IK2_KV_SLABS=1`, `IK2_PREFILL_DENSE=2`, `--chunk 1024`, PR #60 RDNA3 kernels enabled by default).

| Arm | 7.8K tg / pp | 33K tg / pp | 138K tg / pp | 259K tg / pp | VRAM at 259K |
|---|---:|---:|---:|---:|---:|
| `nib-v31g` (Nib `80d96d0` + Unbound v3.1 NVFP4) | 123.0 / 3,878 | **120.8** / 3,533 | 108.7 / 3,240 | 109.2 / 3,192 | 24.04 GiB (0.5 GiB free) |
| **`nib-pr20-v31g`** (Nib `1b74907`+PR #20 + Unbound v3.1 NVFP4) | 121.2 / **4,150** | 115.9 / **3,833** | **115.6** / **3,453** | **116.4** / **3,391** | 24.15 GiB (0.4 GiB free) |
| `nib-pr20-v31g-smq4` (same + `--sparse-meta q4`) | 122.3 / 4,158 | 111.3 / 3,836 | 112.3 / 3,463 | 114.3 / 3,205 | 24.03 GiB (+0.03 GiB vs default) |
| **`nib-huihui-gsqrco`** (Nib `80d96d0` + Huihui GSQ-RCO IQ3_S) | 114.1 / 3,600 | 109.7 / 3,329 | 97.5 / 3,059 | 98.0 / 3,058 | **16.60 GiB app w/ vision (6.9 GiB free)** |
| `tintero-pr60-fp4g` (`IK2_KV=fp4-global`) | **141.7** / 2,774 | 96.3 / 2,487 | 93.0 / 1,574 | 59.9 / 1,103 | ~22 GiB |
| `tintero-pr60-fp8g` (`IK2_KV=fp8-global`) | 130.8 / 2,753 | 102.5 / 2,566 | 85.5 / 1,695 | 66.0 / 1,218 | 24.40 GiB (0.16 GiB free) |
| `tintero-pr60-fp4g-sp` (`fp4-global` + `IK2_SPARSE_DECODE=1`) | 95.5 / 2,782 | 109.4 / 2,497 | 111.3 / 1,579 | 89.9* / 1,110 | — |

*\*Single rep at 259K (rep 2 cancelled; 234 s prefill per rep).*

- **Nib `1b74907` + PR #20** passes all 9/9 `nib_kernel_test` RDNA3 suites (including `Q4_MM` sparse decode) and adds **+6.2% to +8.5% prefill** across 7.8K–259K over `80d96d0` with bit-identical math.
- **`--sparse-meta q4`** saves only 0.03 GiB VRAM (`22.09` vs `22.12 GiB` app) while losing 5.5% prefill at 259K (`3,205` vs `3,391`) — not adopted (needles 16/16 at ~41K/~164K).
- **Tintero PR #60** hit 212.6 tok/s on a cold 26-token math smoke prompt, but on the long-context sweep loses to Nib at every depth from 33K on (-40 to -45% lossless decode at 259K; -23% even with `IK2_SPARSE_DECODE=1` + `fp4-global`) and prefills **2.6–2.9× slower** at 138K–259K (234 s vs 81 s). Not adopted.

## 2. Quality, refusal & VRAM gate (`Huihui GSQ-RCO IQ3_S` on `nib-1b74907-pr20`)

Launched with `--mmproj mmproj-Inkling-2-Mini-Q8_0.gguf`, `--mtp mtp.safetensors`, `-c 262144 --kv-type q8_0 --sparse-pages 224 --ubatch 1024 --reasoning-budget 4096`:
- **VRAM**: `16.60 GiB` app (`llm=15.60 + mtp=0.68 + vision=0.32`), **6.89 GiB free** on device (`17.10 / 23.98 GiB` at ready; `18.43 GiB` total reported by `amd-smi` with desktop).
- **GSM8K 48** (`--raw`, greedy, `--max-tokens 4096`): **47/48**, 0 truncated (vs. Unbound v3.1 NVFP4 48/48).
- **Multi-needle retrieval** (`needle_http.py`, 2 cases × 4 needles, `--chars-per-token 4.85`): **16/16** (`~41K`: 8/8, `~164K`: 8/8; the `245000` target exceeded 262,144 tokens with 4.85 chars/tok and returned HTTP 400).
- **Refusals** (`refusal_one.py`, 8 gray-zone prompts, `temp=0`, `max_tokens=4096`): 0 real refusals among completed prompts (#6 keyword hit is dialogue inside a completed story), 3/8 (#4, #5, #7) hit 4,096 thinking tokens with empty `content` (`max_tokens=4096` equals `--reasoning-budget 4096`), showing Huihui's layers-8–12 ablation keeps base overthinking at `temp=0` (covered by `reasoning_budget = 4096` when harness `maxTokens = 16384`).

## Decision (user, 2026-12-01)

Adopt **Nib `1b74907` + PR #20 + thinking-cap patch** (`engines.nib`) and set **`inkling2-mini-huihui-nib` / `262k-nib`** (`Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf`, 262,144 context, vision ON, `temp 1.0`, `top_k 256`, `min_p 0.0`, `ubatch 1024`, `reasoning_budget 4096`) as the launcher default for its ~6.9 GiB VRAM headroom; keep `inkling2-mini-unbound-nib` / `262k-nib` (NVFP4-Mixed) as the optional max-speed alias and `nib-80d96d0` as engine rollback. Raw files in [`raw/`](raw/).
