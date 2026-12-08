# 2026-12-07/08: Qwen4-35B-A3B Stage 5 quality gates on Avalon `2526ed9b4` (ROCm 10.2.0)

**Setup:** `qwen4-sc117-avalon` / `262k` — `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS`
with 2026-12-07 MTP patch (`e45bb952`, sha256 `8c10000e...`) + ISTA `Qwen4-35B-A3B-ngram-Q8_0.gguf`
(sha256 `537fac73...`), **Avalon `2526ed9b4`** (ROCm 10.2.0, `gfx1100`, HIP-only, `FLASH_ATTN_EXT` 22/22
PASS), `-c 262144 -ctk q8_0 -ctv q8_0 --spec-type draft-mtp --spec-draft-n-max 2 -b 4096 -ub 4096
--cache-ram 6144`, 272 W power cap (`power1_cap=272000000`).

## Decision

**Stage 5 PASS.** Clears both frozen quality gates against the Qwen3.8-27B baseline with **0 loops**,
**0 truncated responses**, and **0 CJK/Hanzi leaks**:

- **Coding suite (`bench/coding_suite.py`):** **6/6 PASS** (`CS1/3/4/5/6` 1/1 on seed 1; `CS2` 2/3 —
  seed 1 missed only the `def iequals` stub in `more.pyi`, seeds 2 and 3 both passed), running
  **1.8–2.9x faster** than the Qwen3.8-27B baseline (`8/8` `--rescore` verified).
- **240K Spanish RULER (`bench/longctx_quality.py`, `q8q8-mtp1`):** **60/60 (100.0%) exact retrieval**
  across 32K, 128K, and 240K (20/20 at every depth, field accuracy 1.0000, exit code 0), at
  **4,357 tok/s** median cold prefill and **167.4 tok/s** median decode at 240K (**11.5x** prefill and
  **5.8x** decode over Qwen3.8-27B at 240K).

## 1. Coding suite (`coding-suite/`)

Launched via `LOCAL_MANIFEST=local.linux.toml python3 scripts/launch.py --background --wait` (full
resolved command, `/v1/models`, and `/props` in [`coding-suite/provenance.txt`](coding-suite/provenance.txt)):

```bash
systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh --allow-running -- env \
  IA_BENCH_INHIBITED=1 BENCH_EXPECT_POWER_CAP_W=272 LOCAL_MANIFEST=local.linux.toml \
  python3 bench/coding_suite.py --run --alias qwen4-sc117-avalon \
  --label qwen4-avalon-rocm102-mtp1207
# CS2 rerun (seeds 2, 3):
... python3 bench/coding_suite.py --run --alias qwen4-sc117-avalon --tasks CS2 --seeds 2 3 \
  --label qwen4-avalon-rocm102-mtp1207-cs2-s23
```

| Task | 27B baseline (seed 1) | Qwen4 Avalon `2526ed9b4` | Turns (27B / Qwen4) | Wall s (27B / Qwen4) | Notes |
|---|---|---|---|---|---|
| CS1 local bug fix | 1/1 | **1/1** | 13 / 12 | 73.1 / **31.8** | 2.3x faster |
| CS2 cross-file change | 1/1 | **2/3** (s1 fail, s2/s3 pass) | 15 / 17, 12, 35 | 261.3 / **95.9–143.6** | s1 missed `def iequals` in `more.pyi`; s2/s3 pass |
| CS3 tool-error recovery | 1/1 | **1/1** | 10 / 14 | 63.8 / **33.6** | 1.9x faster |
| CS4 long context (114K) | 1/1 | **1/1** | 3 / 8 | 324.5 / **112.3** | 2.9x faster |
| CS5 post-compaction | 1/1 | **1/1** | 22 / 22 | 138.8 / **47.8** | 2.9x faster |
| CS6 bounded artifact | 1/1 | **1/1** | 15 / 13 | 43.0 / **20.6** | 2.1x faster |

`--rescore` matched 8/8 episodes (6 seed-1 + 2 CS2 rerun), 0 loops, 0 CJK/Hanzi characters.

## 2. 240K Spanish RULER retrieval (`longctx/`)

```bash
systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- env \
  IA_BENCH_INHIBITED=1 BENCH_EXPECT_POWER_CAP_W=272 BENCH_MODEL=~/models/.../Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-abliterated-mtp20261207-00001-of-00002.gguf \
  python3 bench/longctx_quality.py --run --inhibitor-ok \
    --server ~/engines/avalon-2526ed9b4-rocm102-linux-rocm-gfx1100/llama-server \
    --variants q8q8-mtp1 --ctx 262144 --mtp-n 2 \
    --extra "-b 4096 -ub 4096 --cache-ram 6144"
```

5 documents × 4 questions per depth (60 queries total, temperature 0, thinking disabled, `cache_prompt`
enabled, exit code 0, wall time 15m 01s):

| Depth | Exact match | Field accuracy | Loops / truncated | Finish | Cold prefill med (range, tok/s) | Decode med (range, tok/s) | CJK leaks |
|---|---:|---:|---:|---|---:|---:|---:|
| 32K | **20/20** (100%) | 1.0000 | 0 / 0 | all `eos` | **4,748.7** (4,637.8–4,796.7) | **188.2** (169.9–194.3) | 0 |
| 128K | **20/20** (100%) | 1.0000 | 0 / 0 | all `eos` | **4,508.1** (4,500.1–4,513.1) | **176.8** (164.0–184.8) | 0 |
| 240K | **20/20** (100%) | 1.0000 | 0 / 0 | all `eos` | **4,357.2** (4,355.7–4,381.6) | **167.4** (155.5–173.0) | 0 |
| **Total** | **60/60** (100%) | **1.0000** | **0 / 0** | **60/60 `eos`** | — | — | **0** |

Telemetry (`longctx/telemetry-summary.json`): peak process VRAM **19,615.6 MiB** (19.16 GiB), peak
card-wide VRAM **21,256.1 MiB** (baseline desktop 785.0 MiB, **3,303.9 MiB free**), max edge **70.0 °C**,
max hotspot **91.0 °C**, **0 evicted bytes**. No multilingual fix LoRA is needed.

Owner doc: [`docs/models/qwen4.md`](../../docs/models/qwen4.md).
