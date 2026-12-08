# Qwen4-35B-A3B on Avalon `2526ed9b4` (ROCm 10.2.0) + SC117 MTP 2026-12-07

**Date:** 2026-12-07
**Hardware:** AMD Radeon RX 7900 XTX 24 GB (`gfx1100`), 272 W power cap (`power1_cap=272000000`), Linux ROCm 10.2.0 (`therock-dist-linux-gfx110X-all-10.2.0.tar.gz`, HIP `7.17.26434-0000000`, AMD clang 24 `bdc35841c9`).
**Engine:** `freriadoc/Avalon` `main` `2526ed9b4` (build 12442, HIP-only, `FLASH_ATTN_EXT` 22/22 PASS) vs rollback baseline `avalon-fb78456b1` (ROCm 10.1).
**Model:** `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` patched via `apply_mtp_patch.py` with `IQ3_XXS-mtp-20261207.bin` (`e45bb952`, sha256 `8c10000e...`) + ISTA `Qwen4-35B-A3B-ngram-Q8_0.gguf`.
**External draft tested:** `unsloth/Qwen4-35B-A3B-GGUF` `MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf` (commit `400b9113`, sha256 `09ee7bbe...`).

## Decision

**Adopt `avalon-2526ed9b4` (ROCm 10.2.0) + SC117 MTP 2026-12-07 (`emb-n2`) at `-b 4096 -ub 4096 --cache-ram 6144` (`q8_0/q8_0`, `vram_gib = 20.1`).**

- Beats `avalon-fb78456b1` + Dec 6 in A-B-A by **+9.7% / +6.1% prefill** and **+9.9% / +2.7% decode** at 33K / 260K while using **~500 MiB less peak VRAM** (thanks to `b48f0d84` fused indexer top-k + BF16 hyper-connections).
- Embedded MTP 2026-12-07 `n=2` leads the sweep (**148.0 tok/s** 4-cell mean, 8/8 greedy bit-identical, 0 loops). External `-md Q8_0` is **-18.0% slower** even with `-ngld all` on GPU (121.4 tok/s, +359K `majflt`).
- `-b 8192 -ub 8192` gains +7% prefill but drops decode at 260K and breaches the 2,048 MiB free-VRAM gate (2,036 MiB free); `16384` skipped.
- Clears all cheap gates (`16/16` needles, `0/8` refusals, `186/192` GSM8K parity vs `187/192` baseline) and **50/50** alternating A→B→A multi-turn cache soak cycles with 0 hangs (`#106`/`#110`).

## 1. A-B-A Regression Gate (`-b 4096 -ub 4096`, `n=2`, 2 reps, after discarded warmup)

Base flags: `-c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics --temp 1.0 --top-k 20 --min-p 0.0 --cache-ram 6144 -b 4096 -ub 4096 --spec-type draft-mtp --spec-draft-n-max 2`.

| Arm | 33K pp (tok/s) | 33K tg (tok/s) | 260K pp (tok/s) | 260K tg (tok/s) | Loops | Peak VRAM (MiB) | Free VRAM (MiB) | Desktop (MiB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `A1` (`fb78456b1` + Dec 6) | 3,992.4 | 114.82 | 3,704.8 | 113.22 | 0 | 21,408 | 3,152 | 854 |
| **`B` (`2526ed9b4` ROCm 10.2 + MTP 1207)** | **4,212.6** | **125.14** | **3,972.0** | **116.97** | **0** | **20,921** | **3,639** | 861 |
| `A2` (`fb78456b1` + Dec 6) | 3,688.3 | 112.92 | 3,782.7 | 114.48 | 0 | 22,129 | 2,431 | 885 |
| **Delta B vs mean(A1, A2)** | **+9.69%** | **+9.90%** | **+6.10%** | **+2.74%** | 0 | **-848 MiB** | **+848 MiB** | — |

## 2. MTP 2026-12-07 Sweep (Embedded `Q4_K` `n=1..4` & Conditional `-md Q8_0`)

All 8 arms produced bit-identical greedy (`temp=0, seed=42`, 174 chars) outputs and 0 loops.

| Arm | Code 33K tg | Code 259K tg | Copy 33K tg | Copy 259K tg | 4-cell mean tg | Code pp 33K / 259K | Peak / Free (MiB) | Desktop (MiB) | `majflt` delta |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `emb-n1` | 144.06 | 136.89 | 142.70 | 140.19 | 140.96 | 4,284 / 3,998 | 21,694 / 2,866 | 1,619 | +1,124 |
| **`emb-n2` (winner)** | **164.65** | 119.17 | 145.55 | 162.71 | **148.02** | 4,355 / 4,059 | 22,448 / 2,112 | 1,610 | **+20** |
| `emb-n3` | 119.29 | 123.96 | 162.59 | 168.55 | 143.60 | 4,325 / 4,043 | 21,258 / 3,302 | 920 | +51 |
| `emb-n4` | 125.45 | 133.35 | 144.11 | 155.23 | 139.54 | 4,503 / 3,912 | 20,844 / 3,716 | 957 | +1,390 |
| `md-q8-n2` (default `-ngld auto`) | 119.81 | 96.59 | 134.25 | 62.15 | 103.20 | 4,512 / 4,088 | 21,489 / 3,071 | 733 | +976,168 |
| `md-q8-gpu-n2` (`-ngld all`) | 142.12 | 96.04 | 133.17 | 114.23 | 121.39 (-18.0%) | 4,528 / 4,050 | 21,390 / 3,170 | 1,456 | +359,311 |
| `md-q8-gpu-n3` (`-ngld all`, stopped) | 130.39 | 99.68 | 130.31 | — | — | 4,508 / 4,074 | — | — | — |

## 3. `-b / -ub` Sweep (`emb-n2`, `--cache-ram 6144`)

| `-b / -ub` | Code pp 33K / 259K | Code tg 33K / 259K | Copy tg 33K / 259K | 4-cell mean tg | Peak / Free VRAM (MiB) | Desktop (MiB) | `majflt` delta | Verdict |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **`4096 / 4096`** | 4,502 / 4,024 | 140.3 / 133.3 | 152.4 / 163.3 | **147.3** | **20,781 / 3,779** | 715 | **+18** | **Winner** |
| `8192 / 8192` | 4,810 / 4,337 | 168.7 / 122.6 | 133.8 / 148.2 | 143.3 | 22,524 / 2,036 | 713 | +2,158 | Rejected (<2,048 MiB free) |
| `16384 / 16384` | — | — | — | — | skipped | — | — | Skipped by VRAM gate |

## 4. Cheap Gates & 50-Cycle A→B→A Cache Soak (`4096/4096`, `emb-n2`, `--cache-ram 6144`)

- **Needles (`raw/needles_check.py`, 2K/30K/120K/240K):** **16/16** (4/4 at every depth; 28/28 MTP draft tokens accepted at 240K; peak 21,014 MiB / 3,546 MiB free).
- **Refusals (`refusal_one.py`, 8 gray-zone prompts):** **0/8** refused, 0 loops, all `finish=stop` (1,137–3,709 tokens).
- **GSM8K (`bench/gsm8k_http.py`, greedy, 192 questions A/B):**
  - Initial 48q check scored `46/48` (`47/48` without MTP) vs `48/48` on Dec 6 `fb78456b1`, with 46/48 token-length shifts attributable to Avalon commit `b48f0d84` (`BF16 hyper-connections`).
  - Expanded 192-question A/B confirmed statistical parity: **`avalon-2526ed9b4` + MTP 1207 scored `186/192` (96.88%)** vs **`avalon-fb78456b1` + Dec 6 `187/192` (97.40%)** (`140/144` vs `139/144` on questions 48–191; 0 truncated on both).
- **Prompt cache + 50-cycle `#106`/`#110` soak (`raw/soak_cache.py`, 180K main + 20K side):**
  - Phase 1 A→B→A: cold `50.05 s`, warm `1.38 s`, after 20K side request restored **175,915 / 180,012 tokens (97.72%)** in **1.13 s** (`2.01 s` wall).
  - Phase 2 soak: **50/50** alternating multi-turn A→B→A cycles completed with **0 hangs/timeouts**, cycles 10–50 at **100.00%** cache restore (`median 0.87 s`, `max 1.47 s`), peak VRAM **21,035 MiB** (**3,525 MiB free**), `RssAnon` 1.9–4.4 GiB (`VmSwap` 412 MiB).
