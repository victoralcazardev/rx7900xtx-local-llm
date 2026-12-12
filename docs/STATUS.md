# Status

Setups in use, headline numbers, flag rationale and what is open; other docs link here instead of
repeating them.

**Scope.** Current state only; each open question or next step is one line linking its owner
([`STYLE.md`](STYLE.md) §8). Budget: 1,000 words. Tried and not adopted: [`TRIED.md`](TRIED.md);
planned engine trials: [`ENGINES-EXPERIMENTS.md`](ENGINES-EXPERIMENTS.md).

## Setups in use

`scripts/launch.py` starts `qwen4-sc117-avalon` / `262k` (262,144 context) when called with no alias
(default since 2026-12-06, updated 2026-12-08). Previous default `inkling2-mini-huihui-nib` / `262k-nib`
stays as rollback ([`DECISIONS.md`](DECISIONS.md)); the optional `inkling2-mini-unbound-nib` and the `maya`
`inkling2-mini-unc-q8d` aliases were removed on 2026-12-08 ([numbers](archive/inkling-2026.md)).

### Qwen4-35B-A3B SC117 abliterated on Avalon (`qwen4-sc117-avalon` / `262k`, default)

- **Model**: `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` MTP 2026-12-07 (`e45bb952`, sha256
  `8c10000e…`, 15.54 GB) + ISTA n-gram `Q8_0` (`537fac73…`, 21.76 GB, NVMe mmapped) +
  `mmproj-Qwen4-35B-A3B-BF16.gguf` (`93d26db1…`, CPU vision via `--no-mmproj-offload`, 0 MiB VRAM;
  [owner](models/qwen4.md)).
- **Engine**: `avalon` = [freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` `26bffaeb4`
  (0.8.0-dev build 12475, ROCm 10.2.0 `7.17.26434`, HIP-only, `FLASH_ATTN_EXT` 22/22; speed parity with
  `bd30fae5f`, adopted 2026-12-10 for the #124 long-session fix and `--spec-draft-vocab`; rollbacks
  `bd30fae5f` / `2526ed9b4` ROCm 10.2, `fb78456b1` ROCm 10.1). [`ENGINES.md`](ENGINES.md).
- Turning thinking off needs `chat_template_kwargs: {"enable_thinking": false}` in the request; without it
  Avalon answers HTTP 500 ("Conflicting thinking settings").

```bash
python3 scripts/launch.py            # default above; add --dry-run to print the command
```

### Inkling-2-Mini Huihui GSQ-RCO on Nib (`inkling2-mini-huihui-nib` / `262k-nib`, rollback)

- **Model**: `huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF` `GSQ-RCO` `IQ3_S` (rev `6d8e0e40`, sha256
  `2c687e58…`, 11.43 GB), vision via `mmproj-Inkling-2-Mini-Q8_0.gguf`; the only Inkling alias left.
- **Engine**: `nib` = [Chromadera/nib](https://github.com/Chromadera/nib) `main` `1b74907` + PR #20
  `a533343` + thinking-cap patch
  ([`engine-patches/nib-reasoning-budget-80d96d0.patch`](../engine-patches/nib-reasoning-budget-80d96d0.patch)),
  Arch HIP 10.1, DSpark, `--sparse-pages 224`, Q8_0 KV, `--ubatch 1024`; rollback `nib-80d96d0`
  ([`ENGINES.md`](ENGINES.md)).
- **Numbers**: decode 114.1 / 109.7 / 97.5 / 98.0 tok/s, prefill 3,600 / 3,329 / 3,059 / 3,058 tok/s at
  7.8K / 33K / 138K / 259K; 16.60 GiB app VRAM with vision ON (~6.9 GiB free); GSM8K 47/48, needles 16/16
  ([owner](models/inkling-2-mini.md)).
- **Known defects**: `nib bench` crashes/hangs and `serve` without `--mtp` dies
  ([nib#1](https://github.com/Chromadera/nib/issues/1)); Arch HIP avoids CachyOS `libamdhip64` SIGSEGV
  ([install](sop/install.md#known-errors)); sparse cap 263,680 tokens.

### Other configured setups

| Setup | Alias / profile | State |
|---|---|---|
| Qwen4-35B-A3B SC117 (`amd-engine`, Vulkan) | `qwen4-sc117-amd` / `262k`, `360k` | `6982072` + 17 SC117 patches + `q4x-es`: 179–273 tg to 337K, 6/6 coding (191 s), 20/20 needles to 335K, 2.58 GiB free w/ RAM vision ([results](../results/20261212-qwen4-amd-engine-vulkan/README.md)) |
| Qwen3.8-27B abliterated (huihui) | `huihui-iq3s-mtp` / `262k-q8q51-mtp` | `hip-kvmix` = llama.cpp v0.9.0 + `q8_0`/`q5_1` TILE patch; 22.12 GiB peak; 240K/coding refs from `qwen38-iq3s-mtp` ([owner](models/qwen38-27b.md)) |

### Shared host & harness policy

- **Power**: 272 W permanent cap (driver minimum; stock 303 W) — [`sop/power-cap.md`](sop/power-cap.md).
- **Harness**: one `local-262k` provider on `:8080` at 262,144, exposed via `tailscale serve` without a key
  ([`DECISIONS.md`](DECISIONS.md), 2026-10-23). `check-sync.py` checks provider, port and window.

## Headline numbers

Default `qwen4-sc117-avalon` / `262k` on Avalon `26bffaeb4` (ROCm 10.2.0), 272 W cap
([`26bffaeb4` A-B-A](../results/20261210-qwen4-avalon-main-b7/README.md),
[`bd30fae5f` A-B-A](../results/20261208-avalon-rdna3-update/README.md),
[ROCm 10.2 + MTP](../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md),
[Stage 5 quality](../results/20261207-qwen4-quality/README.md),
[vision](../results/20261208-qwen4-vision/README.md)):

- `26bffaeb4` vs. `bd30fae5f` A-B-A (2026-12-10): pp within ±0.6%, tg within the A1↔A2 spread
  (7–10% on code), greedy identical, 16/16 needles, coding suite 6/6, 80K→137K growing session 8/8,
  10-cycle restore soak ≥97.67%.
- `bd30fae5f` A-B-A at 33K / 259K: decode **130.6 / 121.7 tok/s** prose (**168.3 / 127.6** code), prefill
  **4,778 / 4,268 tok/s** prose (**4,522 / 4,170** code), exact greedy parity vs. `2526ed9b4`, needles
  **16/16** (2K–240K, 28/28 MTP accepted at 240K), **0** loops.
- Quality & soak (`2526ed9b4`, bit-identical greedy parity on `bd30fae5f`): coding suite **6/6** (1.8–2.9x
  faster than 27B), Spanish RULER **60/60 (100%)** at 32K/128K/240K (240K: 4,357 pp / 167.4 tg, 0 loops,
  0 CJK leaks), GSM8K **186/192** (parity vs. 187/192), **0/8** refusals; **50/50** A→B→A soak cycles
  (**97.7–100%** restore in **0.87 s** median, 0 hangs).
- CPU vision (`--no-mmproj-offload`, `2526ed9b4`): 4-quadrant exact in **1.09 s**, **0 MiB** `mmproj` VRAM.
- **21,127 MiB** (20.6 GiB) peak card-wide at 259K (**3,433 MiB** / **3.35 GiB** free, `vram_gib = 20.1`);
  KV `q8_0`/`q8_0` is 3,474 MiB ([stage 3](../results/20261206-qwen4-kv/README.md)).

## Flags and why

Default `262k` profile ([`models.toml`](../models.toml); other setups: [`models/`](models/)):

| Setting | Why |
|---|---|
| `-c 262144` | Matches `local-262k`; deepest measured depth 260K |
| `-ctk q8_0 -ctv q8_0` | KV 3,474 MiB at 262K; `q8_0`/`q4_0` saves 640 MiB with no decode gain and KLD cost ([stage 3](../results/20261206-qwen4-kv/README.md)) |
| `--spec-type draft-mtp --spec-draft-n-max 2` | Embedded MTP 2026-12-07 `n=2` leads (148.0 mean tg); beats `n=1/3/4` and `-md Q8_0` (-18%) ([ROCm 10.2](../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md)) |
| `--cache-ram 6144` | Overrides auto-disable (34.7 > 31.3 GiB RAM): 50/50 A→B→A soak, 97.7–100% restore in 0.87 s median, 1.9–4.4 GiB `RssAnon`, 0 VRAM |
| `-b 4096 -ub 4096` | Overrides `-b 2048 -ub 512`: 4,778 / 4,268 prose pp (4,522 / 4,170 code); `8192` fails 2 GiB free gate |
| `--mmproj … --no-mmproj-offload` | CPU BF16 vision: 4-quadrant PNG exact in 1.09 s, 0 MiB `mmproj` VRAM, text decode unchanged ([vision](../results/20261208-qwen4-vision/README.md)) |
| `--temp 1.0 --top-k 20 --min-p 0.0` | Qwen4 card (`top_p 0.95` is engine default, unset); `min_p 0.0` overrides 0.05 |
| `-fa on -np 1 -ngl all --ctx-checkpoints 10 --metrics` | `[defaults].flags`: FlashAttention, single slot, all layers on GPU, 10 checkpoints, metrics |
| `LD_LIBRARY_PATH` (ROCm 10.2 / Arch HIP) | Avalon uses side-by-side ROCm 10.2.0 (`7.17.26434`); older 10.1 builds use Arch `libamdhip64` against CachyOS SIGSEGV ([install](sop/install.md#known-errors)) |

## Open questions

- **Inkling quality**: coding suite (6 tasks) and 68-case 240K retrieval open — [`models/inkling-2-mini.md`](models/inkling-2-mini.md#comparison-plan-open).
- **Compaction threshold / presence penalty**: A/B waits on coding-suite runs; checkpoints = 10 — [agent-traffic.md](measurements/agent-traffic.md#open-ab-tests).
- **KVMem**: deferred pending real agent run — [kvmem.md](measurements/kvmem.md#kvmem-trial-round-2-and-final-round-2026-09-30-not-adopted).

## Next steps

Execution order: [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md).

1. Finish 240K/330K Spanish RULER on `qwen4-sc117-amd` (`360k`) and decide default promotion ([results](../results/20261212-qwen4-amd-engine-vulkan/README.md)).
2. Publish GitHub release for the adopted engine and repo snapshot ([publish-sync](sop/publish-sync.md)).
2. Confirm harness compaction in the next real session — [agent-traffic.md](measurements/agent-traffic.md#root-cause-speculative-compaction-on-the-local-slot-2026-10-03).
3. Confirm `think-cap` on `262k-nib`; bisect report to nib#1 waits on user OK — [cap](../results/20261125-nib-reasoning-budget/README.md).
4. Qwen4 speed: no urgent work; backlog B1-B6/H1-H2 waits on upstream triggers — [backlog](ENGINES-EXPERIMENTS.md#qwen4-speed-backlog-2026-12-09-waiting-on-upstream).
5. 27B tuning stays paused; engine queue ([queue](ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29)).

## Current profile

Renamed to [Setups in use](#setups-in-use) on 2026-11-23; kept for older links.
