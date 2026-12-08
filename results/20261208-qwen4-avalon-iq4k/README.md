# Qwen4-35B-A3B `Avalon-IQ4K` (5.09 bpw WMMA) — Fail-Fast 262K Trial on 31.25 GiB RAM

**Date:** 2026-12-08
**Hardware:** AMD Radeon RX 7900 XTX 24 GB (`gfx1100`), 272 W power cap (`power1_cap=272000000`), 31.25 GiB host RAM + 31.3 GiB `zram0`, Linux ROCm 10.2.0.
**Engine:** `freriadoc/Avalon` `bd30fae5f` (build 12446, ROCm 10.2.0, HIP-only).
**Model:** [`freriadoc/Qwen4-35B-A3B-Avalon-GGUF`](https://huggingface.co/freriadoc/Qwen4-35B-A3B-Avalon-GGUF) (3 shards, 36.44 GiB total; base `Qwen/Qwen4-35B-A3B`, not abliterated; author KLD `0.0627`, top-1 `92.37%`; packed `IQ4_K`/`IQ5_K`/`IQ6_K` routed experts 20.5 GB + `Q8_0` dense 3.2 GB + `Q5_1` PLE 15.4 GB):
- `00001-of-00003`: sha256 `2e9644dc…` (12.34 GB)
- `00002-of-00003`: sha256 `aaec2366…` (11.43 GB)
- `00003-of-00003`: sha256 `64f04f06…` (15.36 GB)
- External draft: `mtp-Qwen4-35B-A3B-20261207-Q8_0.gguf` (`09ee7bbe…`, 2.0 GB).
**Runners:** [`raw/run_gate1.sh`](raw/run_gate1.sh), [`raw/run_gate2_3.sh`](raw/run_gate2_3.sh), [`raw/run_gate2b_3.sh`](raw/run_gate2b_3.sh), [`raw/cache_check.py`](raw/cache_check.py).

## Decision

**Not adopted (early-stopped after Gate 2 per fail-fast rule; 36.44 GiB shards removed locally to reclaim NVMe space).**

On a **31.25 GiB host**, `Avalon-IQ4K` (36.44 GiB weights + PLE + 2.0 GiB external MTP) fits in 24 GB VRAM remarkably well via Avalon's dynamic GPU expert cache (caching **9,044 / 10,240** experts = **88.3%** in 17.5 GiB VRAM at **96.8% hit rate** with `q8_0/q8_0` KV), **but cannot run with `--cache-ram` on 31.25 GiB RAM and trails the adopted all-VRAM `SC117 IQ3_XXS` default across every speed, latency, and headroom metric**:

1. **`--cache-ram 4096` triggers catastrophic `zram0` swap thrashing on 31.25 GiB RAM** (`zram0` grew **+11,435 MiB** = +11.2 GiB, server `VmSwap` hit **9,503 MiB**, **940,900 `majflt`** in 4 min, 20K side prefill collapsed to **391.8 tok/s / 69.4 s**, 180K A→B→A restore took **32.98 s** vs. **0.87 s** on `SC117`, decode collapsed to **14.3–30.1 tok/s**).
2. **Even with `--cache-ram 0` (no multi-turn side-request cache)**, reading the mmapped 15.4 GB PLE shard alongside 20.5 GB of host-backed experts churns the Linux page cache (**+135,570 `majflt`** over 12 requests): 259K code decode dipped to **76.54 tok/s** on rep 2 (median `106.15` vs. `127.63` on `SC117`), 259K prefill degraded from `4,071 → 3,372 → 2,839 tok/s`, and card-wide free VRAM at `--fit-target 1800` dropped to **1,526 MiB** (<1.5 GiB gate; vs. `3,433 MiB` free on `SC117`).
3. **Host RAM requirement confirmed:** The author's card recommends **64 GB RAM**. On a 64 GB RAM + 24 GB RX 7900 XTX host, `Avalon-IQ4K` is genuinely viable (96.8% expert cache hit rate, `115.7` prose / `151.3` copy tg at 259K with `q8_0/q8_0` KV, 0 loops); on 31.25 GiB RAM it fails Gate 2, so Gate 3 (needles/GSM8K/refusals) and Stage 5 were skipped per fail-fast rules. Note it is also base `Qwen4-35B-A3B` (not abliterated).

## 1. Gate 1 — Load & 33K Probe (`--cache-ram 0`, `-ctk q8_0 -ctv q8_0`, `-b 4096 -ub 4096`, `--fit-target 1800`)

Base flags (NO `-ngl all`): `-c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 --metrics --fit on --fit-target 1800 --moe-cache on --temp 1.0 --top-k 20 --min-p 0.0 --cache-ram 0 -b 4096 -ub 4096 -md mtp-Qwen4-35B-A3B-20261207-Q8_0.gguf --spec-type draft-mtp --spec-draft-n-max 2 -ubd 1024 -ctkd q8_0 -ctvd q8_0`.

| Arm | Ready (s) | 33K pp (tok/s) | 33K tg (tok/s) | Pool (experts) | Hit rate | Peak / Free VRAM (MiB) | `proc_vram` (MiB) | `zram0` Δ (MiB) | Min `MemAvail` (MiB) | `majflt` Δ |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `g1a` (`-ngld all`) | 44 | 4,755.1 | 116.82 | 9,036 (17.5 GiB) | 94.0% | 22,864 / 1,696 | 21,391 | +743 | 4,509 | +10,112 |
| `g1b` (`-ngld auto`) | **27** | 4,659.5 | **119.49** | 9,045 (17.5 GiB) | 93.9% | 22,871 / 1,689 | 21,398 | +870 | 4,663 | +6,527 |

Both cleared Gate 1 with `q8_0/q8_0` KV (`q8_0/q4_0` skipped); `-ngld auto` (omitted) loaded faster and led slightly, so it carried into Gate 2.

## 2. Gate 2A — 33K & 259K Speed (`--cache-ram 0`, `--fit-target 1800`, `-ngld auto`, default `--moe-cache auto`)

| Task | 33K pp / tg | 259K pp / tg (reps) | Loops | Baseline `SC117` (`bd30fae5f`) 33K / 259K tg |
|---|---:|---:|---:|---:|
| Prose | 4,784.4 / 118.72 | 3,875.9 / 115.68 (`121.0, 110.3`) | 0 | **130.56 / 121.72** |
| Code | 3,544.8 / 159.06 | 4,004.8 / 106.15 (`135.8, 76.5`) | 0 | **168.29 / 127.63** |
| Copy | 3,429.0 / 142.05 | 3,105.3 / 151.27 (`150.3, 152.2`) | 0 | 152.4 / 163.3 (`2526ed9b4`) |

- Telemetry: `ready_s = 19`, `peak_vram = 23,034 MiB` (`proc_vram = 21,403 MiB`, **`free_min = 1,526 MiB`** < 1,536 MiB gate at `1,116 MiB` desktop), `peak_rss_anon = 21,824 MiB`, `zram0` Δ `+981 MiB`, `min_mem_avail = 3,991 MiB`, **`majflt` Δ `+135,570`**, expert cache `9,044/9,044` slots filled (`96.8%` hit rate over 1.23M probes, `726` evictions, `0` skips).
- Optional `-ub 16384` skipped (`free_min < 3,072 MiB`).

## 3. Gate 2B — `--cache-ram 4096` A→B→A (`181.5K` main + `20.5K` side, 3 cycles, `--fit-target 2200`)

| Step | Prompt tokens | `cache_n` (restore %) | Wall (s) | `pp` (tok/s) | `tg` (tok/s) |
|---|---:|---:|---:|---:|---:|
| `main-cold` | 181,526 | 0 (0%) | 77.29 | 2,357.2 | 30.08 |
| `main-warm` | 181,542 | 181,522 (99.99%) | 10.86 | 3.2 | 20.64 |
| `side-1` | 20,497 | 0 (0%) | **69.40** | **391.8** | 47.66 |
| `main-after-side-1` | 181,542 | 181,529 (99.99%) | **32.98** | 53.6 | **15.90** |
| `side-2` / `main-after-side-2` | 20.5K / 181.5K | 79.97% / 99.99% | 11.42 / 9.88 | 2,700 / 104 | 73.6 / 29.3 |
| `side-3` / `main-after-side-3` | 20.5K / 181.5K | 79.97% / 99.99% | 7.40 / 6.13 | 3,765 / 134 | 90.3 / **14.31** |

- Telemetry: `peak_zram = 14,869 MiB` (**`zram0` Δ `+11,435 MiB`**), **`peak_vmswap = 9,503 MiB`**, `peak_rss_anon = 24,783 MiB`, `min_mem_avail = 1,295 MiB`, **`majflt` Δ `+940,900`**, `pool = 8,866` experts (`17,182 MiB`), `free_min_MiB = 839` (desktop jumped during swap churn).
- `--cache-ram 6144` and Gate 3 skipped immediately per fail-fast rule. Raw artifacts: [`raw/`](raw/).
