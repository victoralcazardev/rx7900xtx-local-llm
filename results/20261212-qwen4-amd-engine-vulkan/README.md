# Qwen4-35B-A3B SC117 on AMD-XTX-Qwen4-Engine (Rust + Vulkan RADV, `6982072` + 17 SC117 patches)

**Date:** 2026-12-12. **Hardware:** AMD Radeon RX 7900 XTX 24 GB (`gfx1100`), 272 W cap
(`power1_cap=272000000`), 31.25 GiB host RAM, CachyOS Linux (`7.3.8-1-cachyos`), Mesa RADV
`26.3.2-arch3.1` (Vulkan 1.4.363), `rustc 1.100.1`, `glslangValidator 16.6.0`.
**Model:** `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` MTP 2026-12-07 (`8c10000e…`,
15.54 GB) + ISTA `Qwen4-35B-A3B-ngram-Q8_0.gguf` (`537fac73…`, 21.76 GB) +
`mmproj-Qwen4-35B-A3B-BF16.gguf` (`93d26db1…`, 0.90 GB).

## Verdict

- **Adopted as the new default setup (`qwen4-sc117-amd` / `360k`)** in `models.toml` (with `262k`
  as the smaller profile and `qwen4-sc117-avalon` / `262k` kept as rollback), wired across
  `scripts/manifest.py`, `scripts/launch.py`, `bench/gpu_queue.sh`, and the harnesses (`local-360k`).
- **Headline gains vs. Avalon `26bffaeb4` (same SC117 weights, 272 W, `q8_0` KV):**
  - Decode at 33K / 259K / 337K: **179–206 tok/s** prose and **211–273 tok/s** code (**+52% to
    +87%** over Avalon's 124–155 tok/s; flat out to 337K).
  - Real coding suite (`bench/coding_suite.py`): **6/6 PASS** (`6/6` `--rescore` verified) in
    **191.3 s** total vs. **314.2 s** on Avalon `26bffaeb4` (**1.64× faster end-to-end**).
  - Spanish RULER (`32K / 128K / 240K / 330K`, 80 queries): **80/80 (100% exact)**, 0 loops,
    0 truncated, 0 CJK leaks; **334.2 tok/s** at 240K (**2.00×** Avalon's 167.4) and **326.1 tok/s**
    at 330K (`4,297.6` cold pp).
  - Warm load: **5.5–7.4 s** vs. 56–64 s on Avalon (~8× faster).
  - Fits **360,448 context (`360k`)** untiered in VRAM with RAM-protected vision
    (`--vision-reserve 2560`, 0.20 s/image) and **2,585 MiB free VRAM**.

## 1. Build & merge notes

- **Upstream engine:** [Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine)
  `master` `6982072` (adds `chat_template_kwargs.reasoning_effort`, Anthropic `/v1/messages`,
  `--preload`, `--alias`, `--reasoning-budget`, hardened HTTP/image caching, GPU fault guard).
- **SC117 patch series:** [jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx)
  `5329fb2` (`qwen4-35b-a3b-sc117/patches/0001..0017`, originally based on `fdb3d1f`).
- **Merge fix:** 14 Rust files resolved additively (0 GLSL kernel conflicts), plus two untiered-KV
  guards in `crates/engine/src/decode/prefill/attn.rs`: use `crate::attn::score_stride(cache.ctx)`
  and guard `pf_stage` with `&& cache.tiered()` so untiered VRAM contexts above 131K bypass host
  block staging.
- **Verification:** `cargo test --workspace --locked --release` (**0 failed**);
  `verify_sc117_kernels` (**`failures=0`**); `sc117_oracle_parity` (**`mean_kl=3.251e-10`**,
  `max_kl=1.500e-9`, **`same_top=16/16`**); greedy `fib(n)` exact byte match vs. Avalon `bd30fae5f`.

## 2. Phase 1: `fdb3d1f` + 17 patches at 262K (272 W, `PLE_POPULATE=0` vs. `1`)

Same `bench/depth_http.py` cells (`26938` / `204500`, gen 256 × 2, `timing_source: timings`,
thinking off, `temp 1.0`, `top_p 0.95`, `top_k 20`, `min_p 0.0`) as
[`results/20261210-qwen4-avalon-main-b7/`](../20261210-qwen4-avalon-main-b7/README.md):

| Arm | prose 33K / 259K (`tg` / `pp`) | code 33K / 259K (`tg` / `pp`) | Peak VRAM (free) | Host `RssAnon` / `zram` | Kernel log |
|---|---|---|---|---|---|
| Avalon `26bffaeb4` (ref) | 135.0 / 4,798 · 124.0 / 4,253 | 155.4 / 4,623 · 125.9 / 4,241 | 21,272 MiB (3,288) | 1.9–4.4 GiB / 0 MiB | clean |
| `amd-engine` `pop0` | 172.0 / 4,341 · 180.3 / 4,354 | 244.3 / 4,662 · 226.7 / 4,366 | 20,658 MiB (3,902) | 385 MiB / 329–878 MiB | **clean** |
| `amd-engine` `pop1` | **205.7** / 4,362 · **205.6** / 4,316 | **273.3** / 4,618 · **235.1** / 4,321 | 20,474 MiB (4,086) | 216 MiB / 2,905 MiB | 1 Stremio order-0 alloc warn during 52.3 s populate |

- **Host RAM finding (31.25 GiB):** `AMD_ENGINE_PLE_POPULATE=1` maps all 21.8 GB of `Q8_0` n-gram
  rows at startup (52.3 s, 2.9 GiB `zram`, transient reclaim pressure). **`AMD_ENGINE_PLE_POPULATE=0`**
  stays kernel-clean, loads in 5.5–7.4 s, and reaches **265–285 tok/s** on warm code reps.
- **Thinking ON (`pop0`, `gen 512`, `temp 1.0`):** 33K **198.6 tok/s** (`4,632 pp`), 259K **184.4 tok/s** (`4,342 pp`).
- **Needles (`pop0`, 2K/30K/122K/246K):** **16/16**, 0 loops.
- **Prefix cache restore (160K → 15K side → 160K, `PREFIX_CACHE_MB=6144`):** **160,411 / 160,431
  (99.99%)** restored in **0.46 s** wall (`swap_ms = 342.6 ms`).
- **409,600 context (`400k`, text-only):** loads in 7.86 s, **22,242 MiB** VRAM (**2,318 MiB free**).

## 3. Spanish draft shortlist (`draft_vocab_es_q4x.u32`)

Calibrated with `examples/draft_vocab --q4x --size 40960 --prior 24000` over balanced Code (3.0 MB),
English docs (2.2 MB), and Spanish prose + Wikipedia tech (2.6 MB):

- Held-out token coverage (234,824 tokens): Code **99.68%** (stock 99.77%), English **99.63%**
  (stock 99.23%), Spanish **99.14%** (stock **65.17%**), overall **99.51%**.
- Live Spanish A/B (same 256-token prompt, `T=0`, `cache_prompt=false`, 3 reps):
  - `q4x-pl` (Polish): rep 1 **150.9 tok/s** (`123/247` = 49.8%, **49** shortlist misses); reps 2–3 `272.1 / 274.2`.
  - **`q4x-es` (Spanish+EN+Code)**: rep 1 **257.5 tok/s** (**+70.6%**, `141/226` = 62.4%, **2** shortlist misses); reps 2–3 `272.0 / 272.6`.

## 4. Phase 2: Merged `6982072` + 17 patches at `360k` (`360,448`) + RAM-protected vision

Config: `--ctx 360448 --kv q8 --spec 3 --margins 0.5,1,2 --suffix hybrid:12 --prefill f16 --preload --mmproj … --vision-reserve 2560 --prefix-cache-mb 6144 --draft-vocab draft_vocab_es_q4x.u32`, `AMD_ENGINE_PLE_POPULATE=0`.

- **Fit & load:** 5.50 s load, 300/850 MiB of vision weights on GPU (rest streamed from RAM), peak
  card-wide VRAM **21,975 MiB** (**2,585 MiB free**).
- **Features:** `chat_template_kwargs.reasoning_effort` (`low`/`high`) OK, Anthropic `/v1/messages`
  OK, RAM-streamed vision 4-quadrant exact in **0.75 s** wall (**206 ms** encode, 181.7 tok/s),
  greedy `fib(n)` exact match vs. Avalon.
- **Depth sweep (`33K / 259K / 337K`):** prose **178.9 / 188.4 / 190.3 tok/s** (`4,119 / 4,349 / 4,221 pp`);
  code **259.5 / 211.1 / 257.8 tok/s** (`4,274 / 4,342 / 4,247 pp`), 0 loops.
- **Needles (2K / 30K / 122K / 246K / 335K):** **20/20** (335K: 311,117 tokens, 4/4, 33/35 MTP accepted).
- **Coding suite (`bench/coding_suite.py`, seed 1, `6/6` `--rescore` verified):**
  **6/6 PASS** in **191.3 s** total (`CS1` 7 turns 12.0 s, `CS2` 9 / 66.4 s, `CS3` 21 / 28.3 s,
  `CS4` 10 / 57.2 s, `CS5` 9 / 10.2 s, `CS6` 16 / 17.2 s) vs. Avalon `26bffaeb4` 314.2 s (**1.64× faster**).
- **Spanish RULER (`bench/longctx_quality.py`, 5 docs × 4 Q/depth, `T=0`, thinking off): 80/80 (100%):**
  - 32K: **20/20 (100%)**, 0 loops, 0 truncated, 0 CJK, `4,486.6 pp`, **353.4 tok/s** (47.7 s; vs. Avalon 188.2).
  - 128K: **20/20 (100%)**, 0 loops, 0 truncated, 0 CJK, `4,516.9 pp`, **343.1 tok/s** (174.7 s; vs. Avalon 176.8).
  - 240K: **20/20 (100%)**, 0 loops, 0 truncated, 0 CJK, `4,391.9 pp`, **334.2 tok/s** (325.8 s; **2.00×** Avalon 167.4).
  - 330K: **20/20 (100%)**, 0 loops, 0 truncated, 0 CJK, `4,297.6 pp`, **326.1 tok/s** (453.4 s).
- **Kernel note:** one non-fatal `amdgpu: Fence fallback timer expired on ring comp_1.3.0` logged
  during the 337K cold prefill (`PF_MAX_TOK=2048`); 0 resets, 0 hangs, all subsequent needles and
  6/6 coding tasks completed cleanly.
