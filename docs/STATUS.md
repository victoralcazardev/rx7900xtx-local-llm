# Status

Setups in use, headline numbers, flag rationale and what is open; other docs link here instead of
repeating them.

**Scope.** Current state only; each open question or next step is one line linking its owner
([`STYLE.md`](STYLE.md) §8). Budget: 1,000 words. Tried and not adopted: [`TRIED.md`](TRIED.md);
planned engine trials: [`ENGINES-EXPERIMENTS.md`](ENGINES-EXPERIMENTS.md).

## Setups in use

`scripts/launch.py` starts `qwen4-sc117-amd` / `360k` (360,448 context) when called with no alias
(default since 2026-12-12). Previous defaults `qwen4-sc117-avalon` / `262k` (ROCm 10.2, also kept
for runtime `--lora`) and `inkling2-mini-huihui-nib` / `262k-nib` stay as rollbacks
([`DECISIONS.md`](DECISIONS.md)).

### Qwen4-35B-A3B SC117 abliterated on `amd-engine` (`qwen4-sc117-amd` / `360k`, default)

- **Model**: `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` MTP 2026-12-07 (`e45bb952`, sha256
  `8c10000e…`, 15.54 GB) + ISTA n-gram `Q8_0` (`537fac73…`, 21.76 GB, NVMe mmapped) +
  `mmproj-Qwen4-35B-A3B-BF16.gguf` (`93d26db1…`, RAM-protected vision via `--vision-reserve 2560`;
  [owner](models/qwen4.md)).
- **Engine**: `amd-engine` = [Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine)
  `6982072` (Rust + Vulkan RADV, Mesa ≥ 26.2.8) + [jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx)
  `5329fb2` 17 SC117 patches + untiered-KV guard
  ([`amd-engine-6982072-sc117-untiered.patch`](../engine-patches/amd-engine-6982072-sc117-untiered.patch))
  + Spanish+EN+Code shortlist `draft_vocab_es_q4x.u32` (40,960 tokens; [`ENGINES.md`](ENGINES.md)).
- Supports `chat_template_kwargs.reasoning_effort` (`low`/`high`), Anthropic `/v1/messages`, and
  OpenAI `/v1/chat/completions` + tool calls. No `--lora` support (use Avalon rollback for LoRAs).

```bash
python3 scripts/launch.py            # default above (360k); add --dry-run to print the command
```

### Rollback setups

- **Qwen4 on Avalon (`qwen4-sc117-avalon` / `262k`)**: same SC117 weights + 0-VRAM CPU vision on
  [freriadoc/Avalon](https://github.com/freriadoc/Avalon) `26bffaeb4` (ROCm 10.2.0, `q8_0`/`q8_0`
  KV, embedded MTP `n=2`, `--cache-ram 6144`, `-b 4096 -ub 4096`). Prose **130.6 / 121.7** tok/s,
  code **168.3 / 127.6** tok/s at 33K / 259K, 6/6 coding (314 s), 60/60 Spanish RULER, 3.35 GiB free
  ([`26bffaeb4` A-B-A](../results/20261210-qwen4-avalon-main-b7/README.md),
  [owner](models/qwen4.md)). Rollback engines: `bd30fae5f`, `2526ed9b4`, `fb78456b1`.
- **Inkling-2-Mini on Nib (`inkling2-mini-huihui-nib` / `262k-nib`)**: Huihui GSQ-RCO `IQ3_S`
  (`2c687e58…`, 11.43 GB) + vision on [Chromadera/nib](https://github.com/Chromadera/nib) `1b74907`
  + PR #20 + thinking-cap patch (`nib-reasoning-budget-80d96d0.patch`, Arch HIP 10.1): **98–114**
  tok/s, 16.6 GiB VRAM (~6.9 GiB free), GSM8K 47/48, needles 16/16 ([owner](models/inkling-2-mini.md)).

### Other configured setups

| Setup | Alias / profile | State |
|---|---|---|
| Qwen4-35B-A3B SC117 (`amd-engine`, `262k`) | `qwen4-sc117-amd` / `262k` | Smaller window variant (~3.8 GiB free VRAM; [results](../results/20261212-qwen4-amd-engine-vulkan/README.md)) |
| Qwen3.8-27B abliterated (huihui) | `huihui-iq3s-mtp` / `262k-q8q51-mtp` | `hip-kvmix` = llama.cpp v0.9.0 + `q8_0`/`q5_1` TILE patch; 22.12 GiB peak ([owner](models/qwen38-27b.md)) |

### Shared host & harness policy

- **Power**: 272 W permanent cap (driver minimum; stock 303 W) — [`sop/power-cap.md`](sop/power-cap.md).
- **Harness**: `local-360k` (360,448 window) on `:8080` across `omp` (40% / ~144K compaction), clean
  standalone `pi-local` (vanilla Pi `1.10.0`, zero GentlePi, ~58% / 209K compaction), Gentle Shell, and
  Hermes, with `local-262k` kept for rollback (`check-sync.py` verifies all four).

## Headline numbers

Default `qwen4-sc117-amd` / `360k` on `amd-engine` (`6982072` + 17 SC117 patches + `q4x-es`),
272 W cap, Mesa RADV `26.3.2` ([results](../results/20261212-qwen4-amd-engine-vulkan/README.md)):

- **Depth sweep (33K / 259K / 337K, `T=1.0`, thinking off):** prose **178.9 / 188.4 / 190.3 tok/s**
  (`4,119 / 4,349 / 4,221 pp`), code **259.5 / 211.1 / 257.8 tok/s** (`4,274 / 4,342 / 4,247 pp`),
  0 loops (**+52–87%** decode over Avalon, flat out to 337K). Warm load **5.5 s** (~8× faster).
- **Thinking ON (`gen 512`, `T=1.0`, `262k`):** **198.6 / 184.4 tok/s** at 33K / 259K.
- **Spanish shortlist (`q4x-es` vs. `q4x-pl`):** cold Spanish decode **257.5 vs. 150.9 tok/s**
  (**+70.6%**), 99.14% vs. 65.17% held-out ES coverage.
- **Quality gates:** coding suite **6/6 PASS** (`6/6` `--rescore`) in **191.3 s** vs. Avalon 314.2 s
  (**1.64× faster**); Spanish RULER **80/80 (100%)** across 32K / 128K / 240K / 330K (240K:
  **334.2 tok/s** = 2.00× Avalon; 330K: **326.1 tok/s**, `4,298 pp`, 0 loops, 0 CJK); needles
  **20/20** to 335K; `verify_sc117_kernels` 0 failures; `sc117_oracle_parity` `mean_kl=3.25e-10`;
  greedy `fib(n)` exact match vs. Avalon.
- **Cache, vision & headroom:** 160K→15K→160K prefix restore **99.99%** in **0.46 s**; RAM-protected
  vision 4-quadrant exact in **0.75 s** (**206 ms** encode); peak card-wide VRAM **21,975 MiB**
  (**2,585 MiB / 2.52 GiB free**).

## Flags and why

Default `360k` profile ([`models.toml`](../models.toml); other setups: [`models/`](models/)):

| Setting | Why |
|---|---|
| `--ctx 360448 --kv q8` | Fits untiered `q8` KV in VRAM with 2.52 GiB free; matches `local-360k` |
| `--spec 3 --margins 0.5,1,2 --suffix hybrid:12` | Adaptive MTP3 + bounded suffix lookback (`AMD_ENGINE_ADAPT_MTP=1`) |
| `--draft-vocab draft_vocab_es_q4x.u32` | 40,960-token ES+EN+Code shortlist; +70.6% cold Spanish decode, 99.51% overall coverage |
| `--prefix-cache-mb 6144` | Two-level VRAM+RAM prefix cache; 99.99% 160K restore in 0.46 s |
| `--mmproj … --vision-reserve 2560` | Keeps ≥2.5 GiB free VRAM by streaming excess vision weights from RAM (0.20 s/image) |
| `--prefill f16 --preload` | FP16 cooperative-matrix prefill (`PF_MAX_TOK=2048`) + 5.5 s startup preload |
| `AMD_ENGINE_PLE_POPULATE=0` | Avoids faulting 21.8 GB `Q8_0` n-gram table on 31.25 GiB host (`=1` triggers 2.9 GiB zram + alloc warn) |
| `AMD_ENGINE_MVR_IQ_FAST=1`, `FUSED_GU=1`, `DENSE_VLPR=1`, `MV_DECODE_ONCE=1` | SC117 fused IQ gate+up+SwiGLU and decode-once RDNA3 kernels (`verify_sc117_kernels` 0 failures) |

## Open questions

- **Inkling quality**: coding suite (6 tasks) and 68-case 240K retrieval open — [`models/inkling-2-mini.md`](models/inkling-2-mini.md#comparison-plan-open).
- **Compaction / effort level (B10) / harness A/B**: 40% kept ([audit](measurements/pi-local-compaction.md)); replay `<think>` compaction fix & compare `omp`/`pi-local`/`high`/`low` — [agent-traffic.md](measurements/agent-traffic.md#open-ab-tests).
- **KVMem**: deferred pending real agent run — [kvmem.md](measurements/kvmem.md#kvmem-trial-round-2-and-final-round-2026-09-30-not-adopted).

## Next steps

Execution order: [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md).

1. Publish official GitHub release for `amd-engine-6982072-sc117-vulkan-gfx1100` (`Latest`) and repo snapshot ([publish-sync](sop/publish-sync.md)).
2. Confirm landed `strip-stub-last` compaction hygiene (`0/15` replay fires, `-94%` repeats) and compare `omp` vs. `pi-local` in live coding sessions — [pi-local-compaction.md](measurements/pi-local-compaction.md#5-offline-replay-results-and-landed-fix-2026-12-13).
3. Watch `Maggus407/AMD-XTX-Qwen4-Engine` and `jarojarojaro-jaro/7900-xtx` for upstream SC117 rebase and kernel wins ([upstream-watch](sop/upstream-watch.md)).
4. Confirm `think-cap` on `262k-nib`; bisect report to nib#1 waits on user OK — [cap](../results/20261125-nib-reasoning-budget/README.md).
5. 27B tuning stays paused; engine queue ([queue](ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29)).

## Current profile

Renamed to [Setups in use](#setups-in-use) on 2026-11-23; kept for older links.
