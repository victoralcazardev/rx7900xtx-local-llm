# Qwen4-35B-A3B on Avalon `main` `26bffaeb4` — A-B-A vs. `bd30fae5f` and B7 draft-vocab cut

**Date:** 2026-12-10. **Hardware:** AMD Radeon RX 7900 XTX 24 GB (`gfx1100`), 272 W cap
(`power1_cap=272000000`), 31.25 GiB RAM, Linux, ROCm 10.2.0 (HIP `7.17.26434-0000000`, AMD clang 24).
**Model:** `qwen4-sc117-avalon` / `262k`: SC117 GSQ-RCO `IQ3_XXS` abliterated + embedded MTP 2026-12-07,
KV `q8_0`/`q8_0`, `-c 262144 -np 1 --ctx-checkpoints 10 --cache-ram 6144 -b 4096 -ub 4096`,
`--spec-type draft-mtp --spec-draft-n-max 2`, sampling `temp 1.0, top_k 20, min_p 0.0`, thinking off.

## Verdict

- **Adopted Avalon `main` `26bffaeb4` as the `avalon` engine** (user OK, 2026-12-10). Speed ties with
  `bd30fae5f`, and every quality and stability gate passes. It carries the #124 long-session wedge fix and is
  the only engine with `--spec-draft-vocab`. `bd30fae5f` stays as the rollback. No GitHub release yet.
- **B7 rejected.** A `-md` MTP `Q8_0` head cut to `latin.bin` (62,102 ids) loses to embedded MTP `n=2`
  at 259K code by **-33.1%**, far beyond the 6.3% emb1↔emb2 noise.

## 1. Build (`raw/conditions.txt`)

`26bffaeb466520c8a93b0e78d8604aead5e8c0eb` (`0.8.0-dev` build 12475), built with `scripts/build_engine.py`
(same recipe and flags as `bd30fae5f`, no patches, no `libamdhip64` symlink, 11.7 min).
`FLASH_ATTN_EXT` 22/22 PASS. Descends from `3406caddf`. `llama_model_cut_mtp_head` occurs once in
`common/speculative.cpp` at `26bffaeb4` and zero times at `bd30fae5f`.

```bash
R=~/engines/rocm-10.2; export ROCM_PATH=$R HIP_PATH=$R CMAKE_PREFIX_PATH=$R/lib/cmake PATH=$R/bin:$PATH
python3 scripts/build_engine.py --repo https://github.com/freriadoc/Avalon --ref 26bffaeb4 \
  --name avalon-26bffaeb4-rocm102-linux-rocm-gfx1100 --local <local.toml without hip_runtime_lib>
```

## 2. A-B-A `bd30fae5f` / `main` / `bd30fae5f` (`raw/aba/`, `raw/run_aba.sh`)

`ENG_OLD=… ENG_NEW=… MODEL=… bench/gpu_queue.sh -- bash raw/run_aba.sh`. Depth 204500 replaces
207500 because the grown `docs/` corpus now tokenizes 207500 to 262,750 tokens (> 262,144; attempt 1
in `raw/aba-attempt1/`). Cells: 32,979 / 259,061 prose tokens and 33,002 / 259,084 code tokens, 2 repeats, gen 256.

| Arm | prose pp 33K / 259K | prose tg | code pp | code tg |
|---|---|---|---|---|
| A1 `bd30fae5f` | 4,851.0 / 4,228.9 | 130.50 / 121.59 | 4,646.3 / 4,259.0 | 152.48 / 129.90 |
| **B1 `26bffaeb4`** | 4,797.5 / 4,253.3 | 135.01 / 124.04 | 4,623.1 / 4,241.0 | 155.39 / 125.86 |
| A2 `bd30fae5f` | 4,797.9 / 4,254.0 | 134.93 / 125.30 | 4,621.7 / 4,245.2 | 168.34 / 138.79 |
| B vs. mean A | -0.56% / +0.28% | +1.73% / +0.48% | -0.24% / -0.26% | -3.13% / -6.32% |

Greedy `fib(n)` was identical in A1, B1 and A2, with 0 loops. Needles on `main` 16/16 (2K, 30K, 122K, 246K). Peak VRAM
21,272 MiB, **3,288 MiB free**. The selector returned `NONE` (no clean gain). A1↔A2 code tg differs by 10% / 7%, so
B's code cells sit inside the run-to-run spread; prefill is flat.

## 3. Coding suite (`raw/coding/`)

`bench/coding_suite.py --run --alias qwen4-sc117-avalon --label main-26bffaeb4` on `build_info b12475-26bffaeb`:
**6/6 PASS** (CS1 4 turns 6.5 s, CS2 20 / 142.3 s, CS3 8 / 33.1 s, CS4 3 / 65.1 s, CS5 27 / 48.4 s,
CS6 16 / 18.8 s). `--compare` vs. the last baseline (`results/20261207-qwen4-quality/coding-suite/seed1`,
`2526ed9b4`) reports **no regression** (`raw/coding/compare.txt`).

## 4. Growing single-slot session 80K→137K (`raw/grow_session.py`, `raw/run_grow.sh`)

The conversation is resent whole each turn, with production sampling, a stall watchdog of 120 s and a 900 s timeout per request. 8/8 turns, rc 0:

| Turn | prompt | cached | pp | tg | draft accepted / proposed |
|---|---|---|---|---|---|
| 1 | 79,776 | 0 | 4,440.9 | 148.33 | 151 / 205 |
| 2 | 88,100 | 80,031 | 3,885.4 | 132.10 | 126 / 228 |
| 4 | 103,560 | 96,137 | 3,863.5 | 144.51 | 134 / 201 |
| 6 | 120,314 | 111,739 | 3,761.6 | 142.50 | 108 / 162 |
| 8 | 136,973 | 129,592 | 3,810.5 | 135.02 | 138 / 226 |

VRAM held flat at 21,206 MiB. No stall occurred, so the single-slot path shows no #124-class wedge.

## 5. Cache-ram restore soak (`raw/soak/`, `raw/soak_cache.py`)

This is a copy of the 2026-12-07 soak that also records `content`. Settings: `--cache-ram 6144 --batch 4096 --ubatch 4096 --mtp-n 2
--main-tokens 180000 --side-tokens 20000 --cycles 10`. Main-after-side restore was 97.67%. Over 10/10 cycles the A restore
stayed at or above 97.67% (99.99–100% from cycle 2), with 0 hangs, a max A wall of 1.17 s, 0 swap and 3,249 MiB free. Every restored reply is
non-empty and loop-free and continues the document coherently. Avalon #136 (degenerate output after a full RAM-cache
restore with MTP, gfx1200) is open and unfixed in both `26bffaeb4` and `bd30fae5f`. It was not reproduced here.

## 6. B7: `-md` MTP head cut by `--spec-draft-vocab` (`raw/b7/`, `raw/run_b7.sh`, `raw/b7_verdict.py`)

Inputs (`raw/b7/inputs.txt`): Avalon `data/draft-vocab/latin.bin` (62,102 ids, `0b4d93fe…`) and
`en-fr.bin` (69,948, `e9567922…`), and MTP `mtp-Qwen4-35B-A3B-20261207-Q8_0.gguf` (`09ee7bbe…`).
Coverage (`raw/vocab_coverage.py`, server `/tokenize`, all ids counted):

| List | Spanish RULER text | coding-suite tasks | `scripts/` | `docs/` |
|---|---|---|---|---|
| **latin** | **91.62%** | 95.07% | 96.82% | 99.05% |
| en-fr | 78.26% | 99.06% | 99.20% | 99.32% |

`latin.bin` wins on the higher minimum. Attempt 1 aborted on the desktop-VRAM guard (+635 MiB from a browser; `raw/b7/attempt1/`).
Attempt 2 ran four legs with the A-B-A cells and gen 256 × 2. The cut leg logged `MTP draft vocabulary … 62102 tokens`.

| Leg | prose tg 33K / 259K | code tg 33K / 259K | draft accepted | steady `majflt` | free MiB |
|---|---|---|---|---|---|
| emb1 | 124.78 / 117.55 | 151.48 / 125.73 | 1,062 / 1,888 (56%) | 21 | 3,250 |
| `-md` uncut | 94.55 / 110.21 | 153.44 / 77.53 | 1,090 / 1,835 (59%) | 269,611 | 3,394 |
| `-md` cut | 121.62 / 115.33 | 123.98 / 86.83 | 1,028 / 1,931 (53%) | 179,459 | 3,197 |
| emb2 | 131.28 / 126.40 | 154.75 / 133.93 | 1,118 / 1,768 (63%) | 2,357 | 3,364 |

Against mean(emb1, emb2), the cut scores -5.0% / -5.5% on prose (noise 5.1% / 7.3%) and **-19.0% / -33.1% on code**
(noise 2.1% / 6.3%), so the kill rule rejects it. Both `-md` legs take 180K–270K steady-state major faults while
embedded takes ~0–2K: the separate head path keeps faulting the 21.76 GB mmapped n-gram table on 31.25 GiB of RAM.
The penalty is therefore paging, not a structural limit, and the cut does not recover it. Task 10 (quality) was skipped.

## Reproduce

All scripts are in `raw/` (stdlib Python + bash) and run under
`systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- …` with the fail-fast guards
(power cap, `ffmpeg`, desktop VRAM +500 MiB, no other server).
