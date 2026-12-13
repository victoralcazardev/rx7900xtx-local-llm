# 512K tiered KV (`KV_HOT=262144`) on `amd-engine` vs. `360k` untiered

Can the current `amd-engine` build serve `524,288` tokens of lossless `q8_0/q8_0` context by keeping
a `262,144`-token K/V ring in VRAM and the rest in host GTT, and is that better for the coding agent
than the `360k` default? Measured on 2026-12-13 on the real desktop (compositor active). **Not
adopted:** the 512K window works and is exact, but it copy-parks a conversation only up to ~190K,
while `360k` untiered parks 223K at half the pinned host memory.

## Setup

- **Engine:** `amd-engine-6982072-sc117-vulkan-gfx1100` (`Maggus407` `6982072` + 17 `jaro` SC117
  patches + untiered KV guard), Mesa RADV, RX 7900 XTX at 272 W, 31.25 GiB host RAM, TTM GTT
  ceiling 16,002 MiB (engine host budget ~15,750 MiB).
- **Model:** `qwen4-sc117-amd` (SC117 `IQ3_XXS` MTP 2026-12-07 + ISTA `ngram-Q8_0` + `mmproj-BF16`).
- **Flags:** the `360k` profile in `models.toml` with `--ctx 524288`, `KV_HOT=262144` and
  `--prefix-cache-mb 4096` (then `6144`), `PF_MAX_TOK=2048`. Control arms: `--ctx 360448` untiered,
  and `--ctx 360448` with `KV_HOT=131072` for the correctness oracle.
- **Commands** (`raw/`; set `ENGINE_DIR` and `MODELS_ROOT`):
  - `raw/bench_512k_tiered.sh start <tag> [ctx] [kv_hot|none] [pf_max_tok] [prefix_mb]` starts the
    server under `systemd-inhibit` with a 1 s telemetry log (VRAM, GTT, `MemAvailable`, `majflt`,
    `fincore` n-gram residency, NVMe reads, `zram`, junction temperature); `stop` drains with `SIGINT`.
  - `python3 raw/smoke512.py`: chat, `reasoning_content` split, `tool_calls` round trip, 4-quadrant vision.
  - `python3 raw/preempt.py <target_tokens> 0.03,0.1,0.5,0.9 <label>`: request A at depth with
    4 needles, side request B (15K), A again; reads `timings.cache_n` / `parked`.
  - `python3 raw/oracle.py <arm>`: greedy, thinking off, 222K and 295K prompts with needles in the
    cold region, run once per arm and compared byte for byte.

## Results

| Check | 512K tiered | 360K untiered |
|---|---|---|
| Load / card VRAM free (all 850 MiB vision on GPU) | 11.98 s / 3,633 MiB | 5.5 s / 2,585 MiB clean ([`20261212`](../20261212-qwen4-amd-engine-vulkan/README.md)) |
| Idle pinned host GTT (engine `Heap::Host` holds) | 7.3 GiB used (engine holds 6,950 MiB) | 0.4 GiB |
| Chat, reasoning split, tools, 4-quadrant vision | all pass (vision 0.66 s) | all pass |
| Park 157K (`prefix-cache-mb 4096`) | **not parked**, re-prefill 36.0 s | — |
| Park 190K (`6144`) | parked, 189,841 / 189,842 back in 0.86 s | parked, 189,841 / 189,842 in 0.46 s |
| Park 211K (`6144`) | not measured | parked, 211,005 restored in 0.38 s |
| Park 223K (`4096` and `6144`) | **not parked** (twice), re-prefill 50.4 s | parked, 222,777 restored in 0.40 s |
| 296K preemption (above the ring) | park refused as designed, 0 client errors, re-prefill 69.2 s, 4/4 cold needles | — |
| Peak GTT / min `MemAvailable` during parking runs | 11,877 MiB / 12,217 MiB | 7,468 MiB / 17,927 MiB |
| Kernel log (`amdgpu`, alloc) | 0 lines | 0 lines |

All 72 needle lookups across the preemption runs were exact (`raw/preempt_*.json`).

**Tier correctness oracle** (`ctx 360448`, untiered vs. `KV_HOT=131072`, greedy): byte-identical
answers at 221,945 and 295,281 prompt tokens, 8/8 needles placed before the ring start; tiered
prefill wall time +3% at 222K and +15% at 295K (`raw/512k_wave1_oracle.json`).

## Why 512K does not park above ~190K

`Session::make_room` charges `park_size` (two K/V copies plus pooled cells per cache, **plus every
checkpoint slot buffer up to that length**, ~1.4 GiB here) against the `--prefix-cache-mb` shelf
budget (`crates/engine/src/spec/session.rs:228,394`, `crates/engine/src/decode/ckpt/park.rs:27-36`),
and `park_fits` also keeps `HOST_KEEP` = 4 GiB free (`park.rs:446-447`, `ckpt.rs:9`). With 6,950 MiB
of K/V history pinned in GTT, a 223K copy no longer fits; the exact refusing guard was not
instrumented. The untiered `360k` profile keeps its K/V in VRAM, so the same host budget parks 223K.

## Conclusion

- `512k` tiered is correct but brings no usable context for the agent: compaction would have to
  stay at ≤ ~190K for sub-agent returns to stay fast, which `360k` already covers, and it costs
  ~6–7 GiB of pinned host memory and +3–15% prefill at depth.
- Kept `360k` untiered as default and raised `pi-local` compaction from 40% (144,179 tokens) to 58%
  (209,060 tokens, `reserveTokens: 151388`), inside the measured 223K parking range.
- A 4-model, 3-family senior panel reached the same verdict from these numbers. Not measured:
  Wave 2 speed, needles to 480K, Spanish RULER and coding suite on `512k` (stopped by this result).
