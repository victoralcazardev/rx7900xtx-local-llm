# 2026-12-08: Qwen4-35B-A3B 3-Engine 262K Shootout (Avalon vs. Project Maya vs. Strata)

Report-only comparison of the three AMD HIP (`gfx1100`) engines on the identical patched
`SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` (MTP 2026-12-07 `e45bb952`, sha256
`8c10000e...`) + ISTA `Qwen4-35B-A3B-ngram-Q8_0.gguf` (sha256 `537fac73...`) at 262,144 context,
8-bit KV, and 272 W power cap (`power1_cap=272000000`).

## Verdict

**Avalon `2526ed9b4` (ROCm 10.2.0) stays the sole default.** Neither challenger clears the pre-set
promotion-proposal margin (`>= +15%` decode at both 33K and 260K, `<= 10%` prefill loss, 16/16
needles, >95% A→B→A cache restore, `>= 1.5 GiB` free VRAM, and license review):

- **Project Maya `v1.2.6` (`maya-qwen4moe`, HIP)** runs 262K reliably with fast 3 s warm loads and
  working cache/tools, but trails Avalon by **-20.2% / -18.6% prose decode** (`-6%..-22%` code/copy),
  **-49%..-56% prefill**, misses 1 needle at 228K (**15/16**), incurs **1.75M `majflt`**, and carries
  `LicenseRef-Maya-Attribution-1.0` (Condition 2/5 attribution obligations). Note: `v1.2.7` (published
  2026-12-08) is a Windows+NVIDIA compile fix only; Linux/Radeon code and speeds are unchanged.
- **Niko1221/Strata `0.1.76` (`strata` GGUF binary, `hip-rx7900`)** fits all 10,240 experts in VRAM
  and passes **16/16 needles** and tool calls, but trails Avalon by **-18%..-34% decode** and
  **-49%..-64% prefill**, consumes **17.4 GiB host RSS** (staging the ~15 GB expert arena in host RAM
  plus conversation cache), and triggers **15–35 s Linux GPU memory-migration pauses** on this 31.25 GiB
  host. Stopped cleanly via `SIGINT` per the fail-fast rule ([`optimize-setup.md`](../../docs/sop/optimize-setup.md))
  after completing the full primary `--spec 3` speed + 16/16 needle scorecard (skipping `--spec 2/4`).
  Note: Strata `v0.2.29` (`0.1.77`, published 2026-12-08) ships NVIDIA CUDA assets only; `0.1.76` is
  the newest AMD HIP `rx7900` release.

## Provenance

| Engine | Version / Commit | Binary / Asset SHA-256 | License | Runtime |
|---|---|---|---|---|
| **Avalon** (baseline) | `freriadoc/Avalon` `2526ed9b4` (b12442) | `llama-server` `c1a6d940...`, `libggml-hip.so` `4a5edd02...` | MIT | ROCm 10.2.0 (`7.17.26434`) |
| **Project Maya** | `mw00/project-maya` `v1.2.6` (`ed98d3cb`) | `maya-qwen4moe` `cf508faa...` | `LicenseRef-Maya-Attribution-1.0` | ROCm 10.2.0 (`7.17.26434`) |
| **Strata** | `Niko1221/Strata` `0.1.76` (`v0.2.28`, `aa611eaf7274`) | tarball `ea4cbcc9...`, `strata` `353fc527...` | MIT | Portable bundled ROCm 10.2 (`hipblaslt 100200`) |

Strata derived artifacts from patched `SC117 IQ3_XXS` (`8c10000e...`): `trunk40.gguf` `3a80ab5c...`,
`expert-profile.bin` `2d2b771d...`, `mtp-rt-blk40/experts.bin` `c123e97c...`, `mtp-rt-blk40/dense.bin`
`cb512f57...` (full list in [`raw/strata/sha256sums.txt`](raw/strata/sha256sums.txt)).

## Side-by-Side 262K Scorecard (33K / 260K, `bench/depth_http.py`, 272 W)

Avalon baseline numbers from [`20261207-qwen4-avalon-rocm102-mtp1207/`](../20261207-qwen4-avalon-rocm102-mtp1207/README.md)
(`-b 4096 -ub 4096 --cache-ram 6144`, embedded MTP `n=2`, KV `q8_0/q8_0`).

| Metric | **Avalon `2526ed9b4`** (default) | **Maya `v1.2.6`** (`emb-mtp`) | **Strata `0.1.76`** (`--spec 3`) |
|---|---:|---:|---:|
| Prose 33K pp / tg (tok/s) | **4,212.6 / 125.1** | 1,840.2 / 99.9 | 2,095.5 / 102.6 |
| Prose 260K pp / tg (tok/s) | **3,972.0 / 117.0** | 2,021.2 / 95.2 | 1,755.2 / 88.3 |
| Code 33K pp / tg (tok/s) | **4,502 / 140.3–164.7** | 2,127.4 / 131.8 | 1,607.5 / 92.5 |
| Code 260K pp / tg (tok/s) | **4,024 / 119.2–133.3** | 2,067.7 / 104.2 | 2,062.7 / 109.7 |
| Copy 33K / 260K tg (tok/s) | **145.6–152.4 / 162.7–163.3** | 121.9 / 139.3 | 117.4 / 138.8 |
| Peak / Free VRAM (MiB) | **20,781–21,014 / 3,546–3,779** | 22,126 / 2,434 | 21,766 loaded / 2,794 free (10,240/10,240 experts) |
| Host RAM (`RssAnon` / RSS) | **1.9–4.4 GiB** | low (heavy mmap churn) | **17.4 GiB RSS** (+15–35 s GPU pauses) |
| `majflt` delta | **+18 to +20** | +1,749,215 | `--ple-io direct` (bypass page cache) |
| Warm load time (262K) | ~56 s | **3.0 s** | 48.0 s |
| Needles (2K–240K) | **16/16** | 15/16 (missed 1 at 228K) | **16/16** |
| Cache A→B→A (180K + 20K) | **97.7–100%** in **0.87–1.13 s** | **99.73%** in 3.04 s (`MAYA_Q4_SLOT_KEEP=1`) | early-stopped (fail-fast) |
| Tool-call + `reasoning_content` | **PASS** (coding suite 6/6) | **PASS** (smoke) | **PASS** (32K smoke) |
| Loops across all reps | **0** | **0** | **0** |

## Maya `v1.2.6` Secondary Arms (262K, `--kv q8`)

| Arm | Prose 33K / 260K tg | Code 33K / 260K tg | Copy 33K / 260K tg | Code pp 33K / 260K | Peak / Free VRAM (MiB) | Notes |
|---|---:|---:|---:|---:|---:|---|
| `emb-mtp` (default `--prefill-chunk 512`) | **99.9 / 95.2** | **131.8** / 104.2 | 121.9 / 139.3 | 2,127 / 2,068 | 22,126 / 2,434 | Best Maya arm; 15/16 needles |
| `emb-on` (`--drafting on`, mtp+lookup) | 97.8 / 89.8 | 125.1 / 104.9 | 122.9 / **143.8** | 2,186 / 2,070 | 21,990 / 2,570 | Slight copy gain, slower prose |
| `emb-mtp-c4096` (`--prefill-chunk 4096`) | 92.1 / 82.6 | 104.9 / **112.9** | **174.3** / 137.9 | **2,363 / 2,282** | 24,303 / **257** | Breaches 1.5 GiB VRAM margin |
| `ext-q8-mtp` (`--mtp mtp-20261207-Q8_0`) | 98.3 / 84.1 | 110.2 / 87.1 | 121.0 / 126.6 | 2,055 / 1,961 | 23,352 / **1,208** | Slower and breaches 1.5 GiB margin |

Context ladder checks (all loaded cleanly): Maya 32K `17,855 MiB` (8.0 s) → 131K `19,208 MiB` (3.0 s) → 262K `20,884 MiB` loaded; Strata 32K `18,207 MiB` (39.0 s) → 131K `20,101 MiB` (34.0 s) → 262K `21,766 MiB` loaded (48.0 s).

Owner doc: [`docs/models/qwen4.md`](../../docs/models/qwen4.md), [`docs/TRIED.md`](../../docs/TRIED.md).
