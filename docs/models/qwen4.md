# Qwen4: Qwen4-35B-A3B as the launcher default, and the 27B/Flash compatibility notes

Owns the Qwen4-35B-A3B setup that `scripts/launch.py` starts with no alias — `qwen4-sc117-amd` /
`360k` (default since 2026-12-12) and its Avalon rollback `qwen4-sc117-avalon` / `262k`, model,
engine, flags and every measured number — plus the release status of the rest of the Qwen4 line,
the names that look like it, what may carry over from the Qwen3.8 predecessors as a
*hypothesis to re-check*, what fits 24 GB, and which engines claim it. Headline row:
[`../STATUS.md`](../STATUS.md); decision: [`../DECISIONS.md`](../DECISIONS.md). Steps that remain:
[`../sop/new-model.md`](../sop/new-model.md#qwen4-day-one-checklist).

## Status (2026-12-12): `qwen4-sc117-amd` / `360k` on `AMD-XTX-Qwen4-Engine` (Vulkan RADV) is the new default; Avalon moves to rollback

- **Default since 2026-12-12**: `qwen4-sc117-amd` / `360k` = same
  `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` MTP 2026-12-07 (`e45bb952`, sha256
  `8c10000e…`, 15.54 GB) + ISTA `Q8_0` n-gram table (`537fac73…`, 21.76 GB) +
  `mmproj-Qwen4-35B-A3B-BF16.gguf` (`93d26db1…`, RAM-protected vision via `--vision-reserve 2560`)
  on **`amd-engine`** ([Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine)
  `6982072` + [jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx) `5329fb2`
  17 SC117 patches + [`amd-engine-6982072-sc117-untiered.patch`](../../engine-patches/amd-engine-6982072-sc117-untiered.patch),
  Rust + Vulkan RADV, Mesa `26.3.2`) + custom Spanish+EN+Code shortlist `draft_vocab_es_q4x.u32`
  (40,960 tokens). Context **360,448 (`360k`)** untiered `q8` KV in VRAM (**2,585 MiB free**),
  `AMD_ENGINE_PLE_POPULATE=0`, `--prefix-cache-mb 6144`, `--spec 3 --margins 0.5,1,2 --suffix hybrid:12`.
  Launch: `python3 scripts/launch.py` (profile `262k` also configured).
- **Previous default (2026-12-06 to 2026-12-12, now rollback)**: `qwen4-sc117-avalon` / `262k` on
  Avalon `26bffaeb4` (ROCm 10.2.0; rollbacks `bd30fae5f` / `2526ed9b4` / `fb78456b1`), 262,144
  context, KV `q8_0`/`q8_0`, embedded MTP `n=2`, `--cache-ram 6144`, `-b 4096 -ub 4096`, 0-VRAM CPU
  vision (`--no-mmproj-offload`). Kept in `models.toml` as rollback and for runtime `--lora` tests
  (`amd-engine` has no `--lora`). Inkling rollback `inkling2-mini-huihui-nib` / `262k-nib` also stays.
- `Qwen/Qwen4-35B-A3B` and `Qwen/Qwen4-35B-A3B-FP8` were created 2026-12-03 (HF `createdAt`). It is
  neither the 27B nor the Flash class this doc prepared for: a 35B MoE, 3B active. No Qwen4 27B or
  Flash open weights exist yet. Sources: [`SOURCES-upstream.md`](../SOURCES-upstream.md#qwen4-35b-a3b-release-2026-12-05).
- **Card facts** (read 2026-12-05): 35B with 3B active, "plus 20B n-gram embedding and 2B MTP"; 40
  layers as `10 × (3 × (Gated DeltaNet → MoE) → 1 × (Qwen Sparse Attention → MoE))`; QSA 16 Q / 2 KV
  heads, head dim 256, indexer budget 2048 tokens; 256 experts, 8 routed + 1 shared; MTP 1 layer;
  native context 1,048,576; vision encoder. Sampling, thinking mode: `temperature=1.0`, `top_p=0.95`,
  `top_k=20`, `min_p=0.0`, `presence_penalty=0.0`; non-thinking: `temperature=0.7`, `top_p=0.80`,
  `top_k=20`, `min_p=0.0`, `presence_penalty=1.5`. Thinking via `reasoning_effort`
  (`xhigh`/`high`/`low`/`off`, default `high`); `enable_thinking=False` equals `off`.
- **Engine**: llama.cpp PR #33626 (merged 2026-12-03, `74e7f44`, first release b12969) adds Qwen4 on
  the existing `qwen4exp` graph, no new backend kernels; the MTP fix #33778 landed later, so start
  from the newest release (b13007 on 2026-12-05). HIP on gfx1100 is unmeasured, including QSA.
  vLLM/SGLang recipes use NVIDIA-only options (nvfp4 KV, flashinfer) and BF16 does not fit 24 GB.
- **Quant candidate (2026-12-06)**: `ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF` (created 2026-12-05)
  `IQ3_S`: file 16.61 GB, 15.11 GB on GPU (card: without the 1.02 GB token embedding and the 0.49 GB MTP
  layer, which llama.cpp keeps off-GPU / loads only for drafting); task average 99.1% of BF16 (AIME25
  94.33, GPQA-D 86.20, LCBv6 72.19). Other files: `IQ3_XXS` 15.54 / 14.03 GB on GPU (99.6%), `Q2_K_XL`
  14.46 / 12.96 (97.7%), `IQ2_S` 13.39 / 11.88 (96.8%); the n-gram table is separate in `ngram/`, at
  BF16 40.96 GB (card-recommended) or Q8_0 21.76 GB, linked as `…-00002-of-00002.gguf`. Standard GGUF,
  needs llama.cpp with #33626; `mmproj-Qwen4-35B-A3B-BF16.gguf` (0.90 GB) was added 2026-12-06.
- **Fallback (Unsloth)**: `unsloth/Qwen4-35B-A3B-GGUF` `UD-IQ4_XS` (Unsloth names it for the RX 7900 XTX):
  body shard 19.11 GiB (19.1 GiB on GPU), n-gram ("engram") shard 10.73 GiB read from disk with
  `--load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU`. Other files: `UD-Q3_K_XL` 18.03 GiB,
  `UD-IQ4_NL` 20.10 GiB. MTP is embedded; Unsloth measured `--spec-draft-n-max 2` fastest
  (acceptance 0.89 / 0.68 / 0.48-0.51 at n = 1 / 2 / 3).
- **Uncensored**: `alesha-pro/Qwen4-35B-A3B-GSQ-RCO-Uncensored-GGUF` ships the identical ISTA blobs plus a
  projective control vector (`qwen4-35b-a3b-cvec-nht.gguf`, 3 directions/layer, layers 1–39) applied only
  by the CUDA-only alesha-pro/Strata fork; llama.cpp `--control-vector` is additive, so it does not apply.
  The llama.cpp-compatible option is `lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF` (per-layer
  directional ablation, Unsloth UD recipes, n-gram `IQ4_NL` 11.52 GB; refusals 98.1% → 1.0% on 104
  prompts at Q8_0, KL 0.058; no capability benchmark). huihui-ai has no Qwen4 repo (2026-12-06).
- **Plan (user, 2026-12-05)**: wait for ISTA-DASLab Qwen4 quants and newer llama.cpp / Strata, then
  compare quant, context size and quality, speed and engine in one round, plus a Pi harness adapter if
  one exists ([`DECISIONS.md`](../DECISIONS.md)); triggers in [`upstream-watch.md`](../sop/upstream-watch.md).
  The wait condition was met on 2026-12-06 and the round ran; its outcome is
  [below](#measured-on-gfx1100-2026-12-06).
- Before 2026-12-03 the query `author=Qwen&search=Qwen4` returned `[]` (2026-10-23 to 2026-12-02).

## Measured on gfx1100 (2026-12-06)

Reference config: ISTA GSQ-RCO `IQ3_S` (sha256 `8f6eca99…`), n-gram table `Q8_0` as file 2 of 2
(mmapped from the NVMe, lazy, 20,752 MiB on the CPU), KV `q8_0/q8_0`, `-c 262144`, embedded MTP
layer `--spec-draft-n-max 2`, card sampling. Both engines load the embedded MTP layer and the split
n-gram file without extra flags (no `--ple`).

| Stage | Arm | tg / pp tok/s at 7.8K · 33K · 138K · 259K | VRAM free at 259K | Quality | Verdict |
|---|---|---|---|---|---|
| 1 Engine | Avalon `fb78456b1` | 116.0/2,625 · 111.7/2,471 · 112.7/2,252 · 108.9/2,186 | 2.8 GiB | needles 16/16 | **kept** |
| 1 Engine | llama.cpp b13029 | 78.9/2,494 · 77.5/2,260 · 48.7/1,352 · 35.3/924 | 0.6 GiB | needles 16/16 | killed |
| 2 Quant | **SC117 abliterated IQ3_XXS** | — · 118.7/2,318 · — · 112.2/2,173 | 4.4 GiB | GSM8K 48/48, needles 16/16, 0/8 refusals | **kept** |
| 2 Quant | ISTA IQ3_S (reference) | — · 116.7/2,316 · — · 105.5/2,128 | 3.4 GiB | GSM8K 48/48, needles 16/16, 1/8 refusals | reference |
| 3 KV | **q8_0/q8_0** (SC117) | — · 116.6/2,291 · — · 106.2/2,118 | 3.5 GiB, KV 3,474 MiB | needles 16/16 | **kept** |
| 3 KV | q8_0/q4_0 | — · 117.7/2,449 · — · 95.3/2,330 | KV 2,834 MiB | needles 16/16; k8v4 KLD +0.0043 published | dropped |
| 4 Flags | **`-b 4096 -ub 4096 --cache-ram 6144`**, MTP `n=2` | — · 125.3/4,207 (code 134–138) · — · 110.9/3,786 (code 119) | 3.0 GiB (peak 21.0 GiB) | needles 16/16; 99.7% cache restore in 0.32 s | **adopted** |

Evidence: [stage 1](../../results/20261206-qwen4-engine-screen/README.md), [stage 2](../../results/20261206-qwen4-quant-gate/README.md), [stage 3](../../results/20261206-qwen4-kv/README.md), [stage 4 clean](../../results/20261206-qwen4-flags-clean/README.md).

- Avalon needs `chat_template_kwargs: {"enable_thinking": false}` next to `reasoning_effort: off`
  (otherwise HTTP 500, "Conflicting thinking settings").
- Harness effort levels (2026-12-10): omp (`supportsReasoningEffort` + `qwenTemplateReasoningEffort`)
  sends its level as `chat_template_kwargs.reasoning_effort`, so the template, not the server, decides;
  only `low`/`high`/`xhigh` exist (`medium`/`minimal` fail, `off` also needs `enable_thinking: false`).
  Pi (`supportsReasoningEffort: false`) sends only `enable_thinking`, i.e. template default `high`.
  Which level is the speed/quality sweet spot is open: [B10](../ENGINES-EXPERIMENTS.md).
- Defaults that differ: Avalon `--spec-draft-n-max 4`, `--fit-target 400`; b13029 3 and 1024. Both
  apply the GGUF sampling (temp 1.0, top_k 20, top_p 0.95) but keep `min_p 0.05`, so `--min-p 0.0`
  stays a flag.
- The fit math above was low: b13029 used 23,071 MiB against 20,585 projected.

## Measured on gfx1100 (2026-12-07/08): ROCm 10.2, Stage 5, 3-engine shootout and CPU vision

Supersedes the 2026-12-06 `fb78456b1` (ROCm 10.1) + Dec 6 baseline on `qwen4-sc117-avalon` / `262k`
(272 W power cap, KV `q8_0`/`q8_0`, `-c 262144`, `--cache-ram 6144`, `-b 4096 -ub 4096`, embedded MTP
`n=2`, ISTA `Q8_0` n-gram table mmapped from NVMe):

| Wave | Scope | Headline numbers (33K · 260K unless noted) | VRAM / Host RAM | Quality & stability | Verdict |
|---|---|---|---|---|---|
| 3 ROCm 10.2 + MTP 1207 | **Avalon `2526ed9b4`** (ROCm 10.2.0) + SC117 MTP 2026-12-07 (`8c10000e...`) A-B-A vs. `fb78456b1` + Dec 6 | Prose **125.1 / 4,213** · **117.0 / 3,972** (+9.9%/+2.7% tg, +9.7%/+6.1% pp); code **140–165 / 4,502** · **119–133 / 4,024**; copy **146–152** · **163**; emb `n=2` **148.0** 4-cell mean vs. `-md Q8_0` (`09ee7bbe...`) `121.4` (-18.0% even `-ngld all`); `8192/8192` rejected (`2,036 MiB` free) | Card peak 20,781–21,014 MiB (**3,546–3,779 MiB free**, -848 MiB A-B-A); `vram_gib = 20.1`; `RssAnon` 1.9–4.4 GiB | 8/8 greedy bit-identical; **16/16** needles; **0/8** refusals; **186/192** GSM8K (vs. 187/192 baseline); **50/50** A→B→A soak (97.7–100% restore, 0.87 s med, 0 `#106`/`#110` hangs) | **adopted** ([Wave 3](../../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md)) |
| 4 Stage 5 quality | Coding suite (`bench/coding_suite.py`) + Spanish RULER (`bench/longctx_quality.py`, 32K/128K/240K) | Coding suite **1.8–2.9x faster** than 27B baseline; Spanish RULER 240K cold pp **4,357.2** / decode **167.4 tok/s** (11.5x pp / 5.8x tg over 27B) | Peak process VRAM 19,615.6 MiB (card 21,256.1 MiB, **3,303.9 MiB free**), 0 evicted | Coding suite **6/6** (`CS1/3/4/5/6` 1/1, `CS2` 2/3, 8/8 `--rescore`); Spanish RULER **60/60 (100%)** (20/20 each depth); **0 loops, 0 truncated, 0 CJK/Hanzi leaks** | **PASS** ([Stage 5](../../results/20261207-qwen4-quality/README.md)) |
| 5 Shootout (Maya) | Project Maya `v1.2.6` (`ed98d3cb`, `maya-qwen4moe` HIP, best arm `emb-mtp`) | Prose 99.9 / 1,840 · 95.2 / 2,021 (-20.2%/-18.6% tg, -49%..-56% pp vs. Avalon); code 131.8 / 2,127 · 104.2 / 2,068; warm load 3.0 s (`v1.2.7` is Windows+NVIDIA only) | 22,126 MiB peak (2,434 MiB free); +1.75M `majflt` | **15/16** needles (missed 1 at 228K); 99.73% cache restore (3.04 s); tools PASS; 0 loops; `LicenseRef-Maya-Attribution-1.0` | report-only ([shootout](../../results/20261208-qwen4-3engine-shootout/README.md)) |
| 5 Shootout (Strata) | Niko1221/Strata `0.1.76` (`v0.2.28`, `hip-rx7900`, `--spec 3`) | Prose 102.6 / 2,096 · 88.3 / 1,755 (-18%..-34% tg, -49%..-64% pp vs. Avalon); code 92.5 / 1,608 · 109.7 / 2,063; warm load 48.0 s (`v0.2.29`/`0.1.77` CUDA-only so far) | 21,766 MiB loaded (2,794 MiB free, 10,240/10,240 experts); **17.4 GiB host RSS** (+15–35 s GPU pauses) | **16/16** needles; 32K tools PASS; 0 loops; early-stopped per fail-fast rule | report-only ([shootout](../../results/20261208-qwen4-3engine-shootout/README.md)) |
| 6A CPU vision | `mmproj-Qwen4-35B-A3B-BF16.gguf` (`93d26db1...`) + `--no-mmproj-offload` on Avalon `2526ed9b4` | Vision **1.09 s** wall (~0.72 s CPU encode, 119.2 tok/s decode); text-only MTP unchanged (**150.7 tok/s** smoke, **184.2 tok/s** coding prompt, 89.1% accept) | **0 MiB `mmproj` VRAM** (19,223 / 19,286 MiB process VRAM) | Exact 4-quadrant PNG description; `/props` `vision: true, video: true` | **adopted** ([vision](../../results/20261208-qwen4-vision/README.md)) |

Optional `524k` profile trial was skipped at user request; 262,144 remains the configured and verified context window.

## Measured on gfx1100 (2026-12-08, Round 2): Avalon `bd30fae5f`, `Avalon-IQ4K` and screen

Round 2 tested the 4-commit Avalon RDNA3 update (`bd30fae5f`), the 5.09 bpw WMMA `Avalon-IQ4K` pack on 31.25 GiB host RAM, abliterated 4-bit WMMA quant eligibility, and upstream engine updates (272 W power cap, ROCm 10.2.0, `-c 262144`, KV `q8_0`/`q8_0`, `-b 4096 -ub 4096`):

| Wave | Scope | Headline numbers (33K · 259K unless noted) | VRAM / Host RAM | Quality & stability | Verdict |
|---|---|---|---|---|---|
| 1 Engine A-B-A | **Avalon `bd30fae5f`** (build 12446, ROCm 10.2.0, default env) vs. `2526ed9b4` on `SC117 IQ3_XXS` MTP 1207 | Wins **all 8 cells (+4.97% mean**, +1.61% min): prose **4,778.4 / 130.56** · **4,267.7 / 121.72** (+8.39%/+4.30% · +3.30%/+5.13%); code **4,521.9 / 168.29** · **4,169.7 / 127.63** (+5.74%/+8.85% · +1.61%/+2.46%). Opt-in `GDN C64/F16/O16` (`B2`) lifted code pp (`4,753.4 / 4,331.9`) but regressed code tg **-11.36% / -4.13%** (`137.04 / 119.42`) and 259K prose tg (`116.45`) — rejected | Peak 21,127 MiB (**3,433 MiB free**, -44 MiB vs. control); `majflt` Δ `+178` | `FA` 22/22, `GDN` 98/98 PASS; exact greedy `fib(n)` parity (`len=174`); **16/16** needles (28/28 MTP at 240K); 0 loops | **adopted** (`2526ed9b4` and `fb78456b1` stay rollbacks; [Wave 1](../../results/20261208-avalon-rdna3-update/README.md)) |
| 2 Quant fail-fast | `freriadoc/Qwen4-35B-A3B-Avalon-GGUF` (`Avalon-IQ4K`, 5.09 bpw WMMA, 36.44 GiB, base Qwen4) + external `Q8_0` MTP (`09ee7bbe...`) on `bd30fae5f` | GPU expert cache holds **9,044/10,240** experts (88.3%, 17.5 GiB) at **96.8% hit rate**: with `--cache-ram 0`, 259K prose `3,875.9 / 115.68` · copy `3,105.3 / 151.27` · code `4,004.8 / 106.15` (rep 2 dipped to **76.54 tg**); with `--cache-ram 4096`, 181.5K A→B→A restore took **32.98 s** (vs. 0.87 s on `SC117`), 20K side pp **391.8 tok/s**, decode collapsed to **14.3–30.1 tg** | `--cache-ram 4096`: **+11.2 GiB `zram0`** (+11,435 MiB), **9.3 GiB `VmSwap`** (9,503 MiB), **941K `majflt`** (`free_min 839 MiB`). `--cache-ram 0`: **136K `majflt`** (`+135,570`), **1,526 MiB free VRAM** (<1.5 GiB gate) | 0 loops; Gate 3 / Stage 5 skipped per fail-fast rule; base model (not abliterated); viable on ≥64 GB RAM | **not adopted** on 31.25 GiB RAM (shards removed; [Wave 2](../../results/20261208-qwen4-avalon-iq4k/README.md)) |
| 3 Screen | Abliterated 4-bit WMMA desk check + `Strata v0.2.29` / `PolyStrata` + **`project-maya v1.2.8`** (`78a56599`, ROCm 10.2.0) | `DefaultDF` (`IQ4_XS`) & `Qwara` (`UD-Q4_K_M`, `UD-IQ3_S`) hit **0/40** `moe-f16.cu` down-proj layers (downloads skipped); no abliterated Avalon-format quant on HF. `Strata v0.2.29` AMD HIP unchanged (`0.1.76`); `PolyStrata` unchanged (`v0.2.20-poly.12`). `project-maya v1.2.8` (`MAYA_Q4_GPU_SCALE=on`, 96 CUs) lifts 33K prose pp **+25.4%** (`2,181.2` vs. `1,739.0`) at **`94.3` tg** (`92.8` off) — still **-54.4% pp / -27.8% tg** behind Avalon `bd30fae5f` | Maya `v1.2.8`: 22,261 MiB peak (`2,299 MiB` free at `1,778 MiB` desktop) | Early-stopped at 33K per fail-fast rule | **not adopted** ([Wave 3](../../results/20261208-qwen4-round2-screen/README.md)) |

## Stage 4-6 status (2026-12-06)

| Stage | State | Evidence |
|---|---|---|
| 4 Flags (`--cache-ram`, startup, `-ub`/`-b`, MTP `n`, n-gram) | **Clean rerun measured and adopted** (supersedes the VAAPI-contended [2026-12-06 sweep](../../results/20261206-qwen4-flags/README.md)). `--cache-ram 6144` restores 179,494/180,010 tokens (99.71%) in 0.32 s (1.37 s wall) vs. 84.4 s cold at 4.20 GiB `RssAnon` and 0 VRAM delta. `-b 4096 -ub 4096` raises prefill +72.6% / +80.3% (`4,207 / 3,786 tok/s` at 33K / 260K), decode `125.3 / 110.9 tok/s` prose (`134–138 / 119` novel code), 16/16 needles, 3.0 GiB free. MTP `n=2` beats `n=3/4` (-10..-24%) with byte-identical greedy output. `--no-warmup`/`-lm mmap` (56–57 s vs. 56–64 s) and n-gram stacking (+96–97% verbatim 260K copy, -5.4..-5.7% raw median 260K novel code) not adopted | [flags clean](../../results/20261206-qwen4-flags-clean/README.md) |
| 5 Coding suite + 240K retrieval set | **Passed (2026-12-08, Avalon `2526ed9b4` ROCm 10.2.0 + MTP 2026-12-07).** Coding suite **6/6** vs. 27B baseline (`CS1/3/4/5/6` 1/1, `CS2` 2/3, 1.8–2.9x faster, 8/8 `--rescore`); Spanish RULER **60/60 (100%)** across 32K/128K/240K (20/20 each; 240K cold pp 4,357 tok/s, decode 167.4 tok/s, peak process VRAM 19,615.6 MiB / 3,303.9 MiB free); 0 loops, 0 truncated, 0 CJK/Hanzi leaks | [Stage 5 quality](../../results/20261207-qwen4-quality/README.md) |
| 6 Alias, profile, default | **Wired (updated 2026-12-08 Round 2):** `qwen4-sc117-avalon` / `262k` on Avalon `bd30fae5f` (build 12446, ROCm 10.2.0), patched SC117 `IQ3_XXS` MTP 2026-12-07 (`8c10000e...`), `mmproj-Qwen4-35B-A3B-BF16.gguf` + `--no-mmproj-offload`, `vram_gib = 20.1` (supersedes `2526ed9b4` and `fb78456b1`, both kept as rollback engines). The Inkling `262k-nib` setup stays configured as rollback model | [`../STATUS.md`](../STATUS.md), [`../DECISIONS.md`](../DECISIONS.md) |

Closed on 2026-12-08 (Round 1 + Round 2): ROCm 10.2.0 Avalon `bd30fae5f` + MTP 2026-12-07 adopted (exact greedy parity and 16/16 needles over `2526ed9b4`, which passed Stage 5 coding suite 6/6, Spanish RULER 60/60, 0 CJK leaks), 0-VRAM CPU vision adopted, 3-engine shootout completed (`Avalon` leads `Maya v1.2.6`/`v1.2.8` and `Strata 0.1.76`), `Avalon-IQ4K` rejected on 31.25 GiB host RAM (viable on ≥64 GB RAM), and abliterated 4-bit WMMA desk screen found 0/40 eligible down-proj layers. Optional `524k` trial was skipped at user request.

## Setup audit (2026-12-06 evening)

Audit of the live `qwen4-sc117-avalon` / `262k` logs, Avalon `fb78456b1` source, exact GGUF byte ceilings and upstream delta ([sources](../SOURCES-upstream.md#qwen4-audit-and-upstream-delta-2026-12-06-evening)):

- **Prompt cache silently disabled**: because shard 1 (14.47 GiB) + shard 2 n-gram Q8_0 (20.26 GiB mmapped) sum to 34.7 GiB > 31.3 GiB host RAM, Avalon logs `prompt cache disabled, use --cache-ram N to force it` despite ~23.5 GiB free host RAM (`host avail 24121 MiB`). With `-np 1`, any side request evicts the slot and forces a full re-prefill; KV at 262K is 3,474 MiB, so `--cache-ram 6144` or `8192` is the top config fix to test.
- **Hardware ceilings vs. actual** (`scripts/gguf_bytes.py` + `scripts/ceiling.py` against [ceilings.md](../measurements/ceilings.md), 272 W, 902.3 GB/s, 117.2 TFLOPS FP16): exact SC117 byte split is 1.496 GB dense + 0.417 GB `output` (`Q6_K`) + 12.109 GB routed experts (`IQ3_S` 63%, `IQ2_S` 16%, `IQ3_XXS` 8%, `IQ2_XXS`/`IQ2_XS`/`IQ1_M` 13%) + 0.487 GB MTP (`Q4_K`).
  - **Decode**: QSA-sparse bandwidth ceiling at measured docs acceptance (`1.93 tok/step`) is 344.5 / 309.1 tok/s at 33K / 259K; actual 118.7 / 112.2 tok/s is **34.5–36.3%** (vs. 51–74% on Nib IQ3_S). Two draft passes take 1.81 GB/step (~36% of non-KV traffic) because each evaluates the full 248K-vocab `output.weight`.
  - **Prefill**: FP16 ceiling (3B active) is 19,533 tok/s; actual 2,318 / 2,173 tok/s is **11.1–11.9%** (vs. 4,613–5,245 tok/s on Avalon's RX 7900 XT). Three root causes found in source: (1) default `-ub 512` (stage 4 contended `-ub 4096` already hit 3,678–4,205 tok/s), (2) Avalon's fast FP16 WMMA MoE prefill kernel (`moe-f16.cu:830-833`) supports only `IQ2_S/IQ3_K/IQ3_KS/IQ4_NL/IQ4_XS/IQ4_K/IQ5_K/IQ6_K` for gate/up and `IQ4_NL/Q2_0/IQ4_K/IQ5_K/IQ6_K` for down, so 0/40 layers of GSQ-RCO `IQ3_XXS` take it, and (3) ROCm 10.1 build vs. Avalon's recommended ROCm 10.2.0.
- **N-gram precision settled**: Unsloth's KLD table measures `Q8_0` (21.76 GB) at **0.0352** — identical to `BF16` (40.96 GB, 0.0352, RMSE 0.0053) and better than `IQ4_NL` (0.0375). Keep the `Q8_0` table; do not download the 40.96 GB `BF16` file. A 2026-12-13 audit confirmed `amd-engine` already has host-only `GgmlType::BF16` (`256 B/row`, `bf16_to_f32`, 0 MiB VRAM) behind a single dtype gate (`verify.rs:121`) and Avalon loads `BF16` natively, while ISTA never benchmarked `Q8_0` and SC117 measured only `Q8_0` (and documents `IQ4_NL`); however, 38.15 GiB exceeds 31.25 GiB host RAM and forces cold NVMe reads (`~0.54 ms/tok` vs. `~0.08 ms/tok` cached), so `BF16` stays deferred without a targeted factual-recall eval.
- **Next speed lever (desk research 2026-12-09)**: port llama.cpp `#33695` (Qwen4 DFlash2 capture) onto Avalon and A-B-A against MTP `n=2` at 33K / 259K on replayed agent sessions; Strata-rdna3 (182.9 / 236.3 tok/s at 256K on a 128 GB host) stays second because the only 32 GB Qwen4 Strata report shows no decode gain ([sources](../SOURCES-upstream.md#qwen4-speed-research-strata-rdna3-dflash2-and-low-ram-strata-2026-12-09)).
- **Open tuning & hygiene items**: add `vram_gib = 20.5` to `models.toml`; clean `-ub`/`-b` sweep; test `--spec-type draft-mtp,ngram-map-k4v` (and `ngram-simple,draft-mtp`) plus adaptive MTP `n` (2 / 3 / 4); test `--no-warmup -lm mmap` against the 55–178 s load time (Avalon #107 loads in 6–9 s); optional CPU vision (`--mmproj mmproj-Qwen4-35B-A3B-BF16.gguf --no-mmproj-offload`, 0 VRAM); optional all-GPU `524k` profile (~6.95 GiB KV at `q8_0/q8_0` vs. ~5.4 GiB free at 262K); opt-in `LPFchan/Qwen4-35B-A3B-Multilingual-Fix-LoRA` (18.53 MB GGUF) only if Hanzi leaks appear in Spanish sessions.
- **Avalon `fb78456b1` risks**: watch open upstream issues `#106` (decode deadlock on `hipHostFree()` in `seq_snapshots_capture()`), `#110` (streaming queue wedge) and `#108` (`-ub >= 16384` without MTP).

## Runtime gotchas and memory placement (2026-12-07/08)

Hard-won findings from ROCm 10.2 tuning and the 3-engine 262K evaluation on this 24 GB GPU / 31.25 GiB host ([Wave 3](../../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md), [3-engine shootout](../../results/20261208-qwen4-3engine-shootout/README.md)):

- **Weight and n-gram placement across engines** (all three fit the ~14 GiB `SC117 IQ3_XXS` body + ~3.4 GiB 262K 8-bit KV in VRAM; only the 21.76 GB `Q8_0` n-gram table stays off-GPU on NVMe):
  - **Avalon (`bd30fae5f` / `2526ed9b4`, ROCm 10.2)**: maps shard 2 lazily (`mmap`) so Linux serves hot pages from page cache (`+18..+178 majflt` delta), keeping anonymous RAM low (`1.9–4.4 GiB RssAnon` with `--cache-ram 6144`). In contrast, `Avalon-IQ4K` (36.44 GiB weights + PLE plus 2.0 GiB external MTP) pushes host-backed experts + `--cache-ram 4096` past 31.25 GiB host RAM into `zram0` swap thrashing (+11.2 GiB `zram0`, 9.3 GiB `VmSwap`, 941K `majflt`; [Wave 2](../../results/20261208-qwen4-avalon-iq4k/README.md)), confirming the author's 64 GB RAM recommendation.
  - **Project Maya (`maya-qwen4moe v1.2.6`, HIP)**: loads weights directly to VRAM (`3.0 s` warm) and supports multi-turn cache via `MAYA_Q4_SLOT_KEEP=1`, but on-demand n-gram reads incur heavy major page faults (`1.75M majflt`). Set `MAYA_Q4_SLOT_FILE_MIB=0` or a scratch `MAYA_Q4_SLOT_FILE` so it does not write `<model>.q4slots` beside the weights.
  - **Strata (`0.1.76`, `strata` GGUF binary, HIP `rx7900`)**: reads the n-gram table with `--ple-io direct` (bypassing page cache), but loads the ~15 GB expert arena into host RAM before uploading all 10,240 experts to VRAM (~17.4 GiB RSS with `--conversation-cache-mib 6144`). Requires `qwen4_split_gguf.py` → `iq_pack.py --compat-bf16` (Python `regex` must be installed so `strata_tokenizer.py` succeeds and `native_experts.txt` is written, otherwise `strata` aborts demanding AVX-512) → `qwen4_neutral_profile.py` → `qwen4_mtp_rt.py --experts native` + `draft_vocab.bin`. CLI quirk: `./strata --help` segfaults (`exit 139`) after printing usage; bare `./strata` exits cleanly (`exit 2`). `STRATA_RDNA23=1` applies only to `.strata` packs, not GGUF GSQ-RCO.
- **Avalon `b48f0d84` (BF16 hyper-connections)**: introduces minor greedy trajectory differences vs. `fb78456b1` (`46/48` vs. `48/48` on the first 48 GSM8K prompts), confirmed statistical parity on 192 questions (`186/192` vs. `187/192`; questions 48–191 `140/144` vs. `139/144`).
- **External `-md Q8_0` MTP on Avalon**: default `-ngld auto` offloads the external draft model to CPU (`103.2 tok/s`, `+976K majflt`); even forced onto GPU (`-ngld all`), `-md Q8_0` is **-18.0% slower** than embedded MTP 2026-12-07 `n=2` (`121.4` vs. `148.0 tok/s`, `+359K majflt`).

## Uncensored GSQ-RCO files (desk review, 2026-12-06)

| Repository | What it is | Verdict |
|---|---|---|
| [`SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF`](https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF) | ISTA IQ3_XXS / IQ2_S with a rank-2 abliteration of 78 residual writers (layers 8-33) re-encoded to the same GSQ-RCO types; 833/911 tensors byte-identical, MTP kept; card KLD 0.058 vs. ISTA; loads on stock llama.cpp | **chosen** (no IQ3_S build) |
| [`alesha-pro/Qwen4-35B-A3B-GSQ-RCO-Uncensored-GGUF`](https://huggingface.co/alesha-pro/Qwen4-35B-A3B-GSQ-RCO-Uncensored-GGUF) | ISTA files byte-identical (same LFS oids); uncensored only through a control vector on a CUDA-only Strata fork (`--cvec-mode project`) | not usable here |
| [`onemunanoyo/Qwen4-35B-A3B-GSQ-RCO-Abliterated-GGUF`](https://huggingface.co/onemunanoyo/Qwen4-35B-A3B-GSQ-RCO-Abliterated-GGUF) | IQ3_S / IQ3_XXS, method not stated, PPL 6.007 → 6.501 for IQ3_S (+8.2%), no KLD | not chosen |
| [`Abiray/Qwen4-35B-A3B-GSQ-RCO-Uncensored-abliterated-GGUF`](https://huggingface.co/Abiray/Qwen4-35B-A3B-GSQ-RCO-Uncensored-abliterated-GGUF) | README is frontmatter only; files larger than the ISTA grid | not chosen |

## Fit on 24 GB (estimate, 2026-12-06)

**Measured 2026-12-06**: the default runs 262K at 19.6–20.5 GiB card-wide with 3.5–4.4 GiB free and a
3,474 MiB KV buffer ([stage 3](../../results/20261206-qwen4-kv/README.md)). The per-token KV figures below
agree within ~5%; the estimate's buffer and desktop allowances were the part that ran low. The arithmetic
stays as the pre-run fit.

From the official `config.json`: 10 full-attention layers × 2 KV heads × head_dim 256, plus 1 MTP
full-attention layer; the indexer (1 KV head × 128) is counted f16 uncompressed as an upper bound; the 30
Gated DeltaNet layers hold a fixed state, not a KV cache. Estimate only: measure with `--fit` (checklist
step 4). It supersedes the 2026-12-05 estimate of ~3 GB at 262K `q8_0`, which counted neither the MTP
layer nor the indexer.

| KV (`-ctk` / `-ctv`) | Per token | 262K | 1M |
|---|---|---|---|
| f16 / f16 | 24.5 KiB | 6.12 GiB | 24.5 GiB |
| q8_0 / q8_0 | 14.2 KiB | 3.55 GiB | 14.2 GiB |
| q8_0 / q4_0 | 11.4 KiB | 2.86 GiB | 11.4 GiB |
| q4_0 / q4_0 | 8.7 KiB | 2.17 GiB | 8.7 GiB |

Calibration: Avalon measured ~11 KiB/token with `q8_0`/`q4_0` on gfx1100
([freriadoc/Avalon#107](https://github.com/freriadoc/Avalon/issues/107)), ~6% under this estimate.

Max context with 23.0 GiB usable, 1.5 GiB of compute buffers (assumed, confirm with `--fit`) and the
0.45 GiB Q4_K MTP draft on the GPU:

| File | Weights on GPU | KV budget | f16 / f16 | q8_0 / q8_0 | q8_0 / q4_0 |
|---|---|---|---|---|---|
| ISTA `IQ3_XXS` | 13.07 GiB | 7.98 GiB | 333K | 575K | 714K |
| ISTA `IQ3_S` | 14.07 GiB | 6.97 GiB | 291K | 503K | 624K |
| Unsloth `UD-IQ4_XS` | 19.09 GiB | 1.95 GiB | 81K | 140K | 174K |

Field check of the buffer assumption: `UD-IQ4_XS` runs 262K at `q8_0` in 23.3 GB on Vulkan
(qze1ov/rdna3-local-llm-notes), so 1.5 GiB of buffers is pessimistic.

Placement for `IQ3_S` at 262K `q8_0`: GPU ~19.1 GiB (weights 14.07 + MTP 0.46 + KV 3.55 + buffers ~1.5),
~4 GiB free. RAM: `token_embd` 1.02 GB plus the memory-mapped n-gram table; with ~21 GiB of page cache
available on this 31.25 GiB desktop the Q8_0 table (21.76 GB) fits only partly and the BF16 one (40.96 GB)
does not. The NVMe (`models_root` in `local.toml`; 333 GB free on 2026-12-06 against 60 GB on the home
partition) holds every file and serves the n-gram pages that miss the cache, never the HDD. Strata's Ultra
pack (28.08 GB) would not fit the GPU and brings back expert streaming. Unverified until measured.

## Engines for Qwen4 on gfx1100 (desk review, 2026-12-06)

What the sources claim; nothing below was run on this card ([sources](../SOURCES-upstream.md#qwen4-quants-and-engines-2026-12-06)).

| Engine | Qwen4 | gfx1100 | GSQ-RCO | 7900-class number |
|---|---|---|---|---|
| [Avalon](https://github.com/freriadoc/Avalon) (`qwen4-fixes-2026-12-05`, llama.cpp fork) | yes | 7900 XT and XTX users | unverified | RX 7900 XT, 256K, median of 3: 122 / 147 / 137 / 123 tok/s at short / 32K / 131K / 250K, prefill 5,245 → 4,952 tok/s. [#107](https://github.com/freriadoc/Avalon/issues/107) single run, AtomicChat AD-IQ3_S, `-ctk q8_0 -ctv q4_0`, repetitive probe (MTP acceptance 1.0, best case): 184.9 tok/s, 4,613 prefill at 262K. Known: hangs at warm-up without an MTP draft; a BF16 MTP draft aborts (use Q8_0); the [#99](https://github.com/freriadoc/Avalon/issues/99) SIGSEGV came from CachyOS `hip-runtime-amd` 10.1-2.1, fixed by Arch's runtime via `LD_LIBRARY_PATH` or 10.2-1 |
| llama.cpp mainline (v1.1.1 / b12977 the first stable with #33626; MTP fixes #33702, #33778 in b13004+) | yes | HIP sparse FA exists only for GCN ([PR #30370](https://github.com/ggml-org/llama.cpp/pull/30370)), so RDNA3 runs QSA dense with a mask (inference, not measured) | yes (card) | 7900 XT, Vulkan + MTP: 98.2 / 93.1 / 80.8 tok/s at 65K / 131K / 262K, prefill 437-459 (Avalon#99 field). Open: #33882 garbled output on gfx1152, #30884 HIP WMMA FA garbage (field) |
| [Strata](https://github.com/Niko1221/Strata) v0.2.28 (`strata-q4-lite` 0.1.74.1, AMD Linux) | yes | release numbers | no: the GGUF path is pinned to Unsloth UD quants (`qwen4_family.py`) and there is no Q1_0 dot kernel | RX 7900 XT: a 16K prompt takes 8.9 s vs. 16.9 s, decode with draft ×1.09. KV int8 / fp16 / k8v4 / q4_0 (fp8 is CUDA-only); DFlash2 refuses the Qwen4 geometry |
| [jordan01236/strata-qwen4](https://github.com/jordan01236/strata-qwen4) (unofficial, base `781d7d55a`) | yes | 7900 XT, 20 GB | unreported | `UD-IQ3_XXS`: 140-176 tok/s and ~3,400 prefill at 38K, against 88-91 tok/s and ~1,040 for official Strata in the same report (self-reported); int8 KV stable to 192K; needs `STRATA_HIP_FAST_DEC=0` |
| [PolyStrata](https://github.com/simplexai-labs/PolyStrata) v0.2.20-poly.11 | yes, via `strata-poly` | RX 6700 XT (RDNA2) measured; `gfx1100` compiles under ROCm 10.2, hardware run still pending | Unsloth GGUFs only | none on `gfx1100` yet; adds `--ple-direct`, 2-bit MTP head (`STRATA_QWEN4_DRAFT_HEAD2=1`) and `--drafter dflash2` on HIP |
| [Project Maya](https://github.com/mw00/project-maya) v1.2.4 (`maya-qwen4moe`) | yes | AMD ROCm/HIP matrix-core kernels (v1.2.0–1.2.4, *preview* on GPU) | official picker = Unsloth 23 GGUFs (`q4_gguf.cpp` defines `iq3_s`/`iq3_xxs`, untested on HIP) | Radeon 8065S gains (+2.2x pp, +34%/+6% tg); SSD n-gram (0 RAM), 8-bit KV, `--drafting mtp\|lookup\|both`; no `gfx1100` number yet |

Set aside, no gfx1100 Qwen4 path: [Nib](https://github.com/Chromadera/nib) v0.5.1 (Inkling only, no Qwen4 activity); Tintero (PR #95 Qwen4 is a native CUDA backend; HIP is Inkling-only); alesha-pro/Strata (CUDA sm_86 only); [Neroued/ninfer](https://github.com/Neroued/ninfer) and `ashalliants/ninfer-3090` (CUDA only; community AMD ports `jmander11/ninfer-amd-r9700` / `bratnieks/ninfer-amd` target RDNA4 `gfx1201` and 27B only);
[Basalt](https://github.com/jesdga95/basalt) and the `kaushikvira/Qwen4-35B-A3B-nvfp4-basalt` pack ("NVIDIA Blackwell GPU (compute capability 12.0)", CUDA 13;
Qwen4 arrived in 0.7.0, and the 0.7.0 long-prompt tail loss is #1575 on BF16 hyper-connection packs, with
`--prefill 512` as the workaround, fixed on main `97c10413a`).

Measured 2026-12-06 ([stages 1-3](#measured-on-gfx1100-2026-12-06)): Avalon `fb78456b1` won the engine
screen, SC117 the quant gate and KV `q8_0`/`q8_0` the KV arm; the ISTA reference file stays the measured
foil for the next comparison round.

## Names that are not Qwen4

| Name | What it actually is |
|---|---|
| llama.cpp `qwen4exp`, HF tag `qwen4_exp` | Qwen3.8-Flash-Next, the experimental architecture preview (tag read on its card 2026-11-29; llama.cpp's `qwen4exp` fixes are in [`DECISIONS.md`](../DECISIONS.md)) |
| `Harsha001/Qwen4-Flash-Next-ROCmFPX` | a third-party ROCm conversion, no Qwen weights published |
| `gxunda/Qwen4-27B-Upcycle-PLE` | an upcycle (continued training) of Qwen3.8-27B, not a new Qwen model |

A bare `search=Qwen4` listing also returns mirrors, finetunes and test fixtures: only `author=Qwen`
counts as a release.

## What transfers from the predecessors (re-check on the card, never copy)

**27B class.** Start from the current 27B profile, `qwen38-iq3s-mtp` / `262k-q8q51-mtp` on `hip-kvmix`:
KV `q8_0`/`q5_1`, MTP n=3, `-ub 256`, 262,144 context ([`qwen38-27b.md`](qwen38-27b.md)). Head dim 256
with GQA 6 is the only shape the `q5_1` V TILE path was measured on, so a different attention shape needs
the FA shape check first (checklist step 3).

**Flash class.** Qwen3.8-Flash-Next is a 125B MoE with 6B active per token, "plus 51B n-gram embedding
and 4B MTP" (card, 2026-11-29). It did not fit this 32 GiB host: its 39.4 GiB of experts exceeded GPU
caches plus page cache, so requests read the drive (2.6-12.8 tok/s) except the one set that fit RAM
([`strata-qwen-flash-next.md`](strata-qwen-flash-next.md)). A Qwen4 Flash of similar size meets the same
wall, in this order: llama.cpp `--n-cpu-moe`, then `--moe-cache-mib` (checklist step 7), with every model file
on the NVMe; Strata, the third rung, was retired on 2026-12-09 ([`../archive/strata-2026.md`](../archive/strata-2026.md)).

## Day one

Done on 2026-12-06: `qwen4-sc117-avalon` / `262k` is wired and is the launcher default (stages 1-6 above,
queue row Q9 in [`../ENGINES-EXPERIMENTS.md`](../ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29)). For a
future Qwen4 model (27B, Flash) the steps stay: card first,
[`../sop/new-model.md`](../sop/new-model.md#qwen4-day-one-checklist), with the C1 gate of the
[2026-10-18 plan](../ENGINES-EXPERIMENTS.md#current-plan-2026-10-18) — suite pass rate at least the
27B's with no task lost, 262K kept, 240K tg >= 19.3 tok/s.

## Measured on gfx1100 (2026-12-12): `AMD-XTX-Qwen4-Engine` (`6982072` + 17 SC117 patches, Vulkan RADV)

Same SC117 `IQ3_XXS` MTP 2026-12-07 weights, 272 W power cap, 31.25 GiB host RAM, Mesa RADV `26.3.2`
([full write-up](../../results/20261212-qwen4-amd-engine-vulkan/README.md)):

| Phase / Check | Headline numbers | VRAM / Host RAM | Quality & stability | Verdict |
|---|---|---|---|---|
| Phase 1 (`fdb3d1f` + 17 patches, `262k`, `PLE_POPULATE=0` vs. `1`) | `pop0`: prose **172.0 / 180.3** (`4,341 / 4,354 pp`), code **244.3 / 226.7** (warm `285.4 / 265.3`), thinking ON `198.6 / 184.4`, load 7.4 s; `pop1`: prose `205.7 / 205.6`, code `273.3 / 235.1` (52.3 s populate); 160K→15K→160K restore **99.99%** in **0.46 s**; `400k` text-only fits (2,318 MiB free) | `pop0`: 20,658 MiB peak (**3,902 MiB free**), `RssAnon` 385 MiB, kernel clean; `pop1`: 2.9 GiB `zram` + Stremio order-0 alloc warning | 16/16 needles, 0 loops; GPU vision 0.16 s exact | **`PLE_POPULATE=0` adopted** |
| Spanish draft shortlist (`draft_vocab_es_q4x.u32`, 40,960 tok) | Cold Spanish decode **257.5 vs. 150.9 tok/s** (`q4x-pl`, **+70.6%**, 2 vs. 49 shortlist misses); warm reps `272.0–272.6`; held-out coverage Code 99.68% / EN 99.63% / **ES 99.14%** (stock 65.17%) | 160 KiB shortlist file | Lossless draft-only shortlist | **adopted** |
| Phase 2 (merged `6982072` + 17 patches + untiered KV guard + `q4x-es`, **`360k`** + RAM-protected vision) | Load **5.50 s**; depth 33K / 259K / 337K prose **178.9 / 188.4 / 190.3** (`4,119 / 4,349 / 4,221 pp`), code **259.5 / 211.1 / 257.8** (`4,274 / 4,342 / 4,247 pp`); RAM vision 0.75 s wall (**206 ms** encode); Anthropic `/v1/messages` & `reasoning_effort` OK | 300/850 MiB vision on GPU (`--vision-reserve 2560`), peak card VRAM **21,975 MiB** (**2,585 MiB free**) | `verify_sc117_kernels` 0 fail; `sc117_oracle_parity` `mean_kl=3.25e-10` (`16/16`); greedy `fib(n)` exact vs. Avalon; **20/20** needles to 335K; coding suite **6/6** in **191.3 s** (1.64× vs. Avalon 314.2 s); Spanish RULER **80/80** (32K/128K/240K/330K; 240K **334.2** = 2.00× Avalon, 330K **326.1** tok/s, 0 loops, 0 CJK) | **adopted as new default (`qwen4-sc117-amd` / `360k`)** |

- **Why `360k` stays the VRAM ceiling over `400k+`/`450k` (2026-12-13):** `q8` KV across the 10 trunk + 1 MTP full-attention caches scales at **12.375 KiB/token** (`+594 MiB` per +48Ki tokens; 30 GDN layers fixed at `62.8 MiB`). Real desktop `360k` sessions already dipped to **1,143 MiB free** (`23,416 MiB` peak) and logged one `VK_ERROR_DEVICE_LOST` reset (`153601`); `400k+` removes safe desktop headroom ([real-session VRAM ceiling](../measurements/pi-local-compaction.md#1-real-session-vram-ceiling-360k-vs-400k)).

## Measured on gfx1100 (2026-12-13): 512K tiered KV on `amd-engine`

- `--ctx 524288` with `KV_HOT=262144` runs on the current build with no code changes. It loads in 12 s, leaves 3.6 GiB of VRAM free with vision on the card, pins 6.8 GiB of host GTT, and the tier is exact: the greedy output matches untiered byte for byte at 222K and 295K.
- **Not adopted.** Copy-parking (a sub-agent side request, then a return) works only up to ~190K, and only with `--prefix-cache-mb 6144`. At 223K the park is refused (50 s re-prefill), because checkpoint slots and `HOST_KEEP` 4 GiB share the host budget with the K/V history. `360k` untiered parks 223K in 0.40 s. Evidence: [`20261213-qwen4-amd-engine-512k-tiered`](../../results/20261213-qwen4-amd-engine-512k-tiered/README.md).
- Follow-up adopted: `pi-local` compacts `local-360k` at 58% (209,060 tokens) instead of 40%.

## Installed profile (`qwen4-sc117-amd` / `360k`, default; `qwen4-sc117-avalon` / `262k`, rollback)

Every value below comes from a measurement on this card or from the Qwen4 card. See [`models.toml`](../../models.toml) for the full env block and the `qwen4-sc117-avalon` / `262k` rollback profile.

```toml
[models.qwen4-sc117-amd]
gguf = "Qwen4-35B-A3B-abliterated-GSQ-RCO-SC117/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-abliterated-mtp20261207-00001-of-00002.gguf"
mmproj = "Qwen4-35B-A3B-GSQ-RCO/mmproj-Qwen4-35B-A3B-BF16.gguf"
backend = "amd-engine"
mtp = true

[models.qwen4-sc117-amd.sampling]
temp = 1.0                                       # Qwen4 card (top_p 0.95 & min_p 0.0 built in)
top_k = 20

[models.qwen4-sc117-amd.profiles."360k"]
context = 360448
kv = ["q8_0", "q8_0"]
spec_n_max = 3
margins = "0.5,1,2"
suffix = "hybrid:12"
prefix_cache_mb = 6144
draft_vocab = "draft_vocab_es_q4x.u32"
vision_reserve = 2560
vram_gib = 20.1
```

## How to re-check

```bash
# Released? A non-empty list means read the card before anything else (new-model.md step 1).
curl -s 'https://huggingface.co/api/models?author=Qwen&search=Qwen4'
# Newest Qwen repos with creation dates (lastModified is a bulk touch).
curl -s 'https://huggingface.co/api/models?author=Qwen&sort=createdAt&direction=-1&limit=10' \
  | python3 -c 'import json,sys;[print(m["createdAt"][:10],m["id"]) for m in json.load(sys.stdin)]'
```
