# Status

Setups in use, headline numbers, flag rationale and what is open; other docs link here instead of
repeating them.

**Scope.** Current state only; each open question or next step is one line linking its owner
([`STYLE.md`](STYLE.md) §8). Budget: 1,000 words. Tried and not adopted: [`TRIED.md`](TRIED.md);
planned engine trials: [`ENGINES-EXPERIMENTS.md`](ENGINES-EXPERIMENTS.md).

## Setups in use

`scripts/launch.py` starts `qwen4-sc117-avalon` / `262k` (262,144 context) when called with no alias: the
default since 2026-12-06. The previous default, `inkling2-mini-huihui-nib` / `262k-nib`, stays as rollback ([`DECISIONS.md`](DECISIONS.md)).

### Qwen4-35B-A3B SC117 abliterated on Avalon (`qwen4-sc117-avalon` / `262k`, default)

- **Model**: `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF`
  `Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-abliterated-00001-of-00002.gguf` (sha256 `2904df73…`, 15.54 GB; rank-2
  abliteration of 78 residual writers in layers 8-33, MTP layer kept). File 2 of 2 is the ISTA n-gram
  table Q8_0 (sha256 `537fac73…`, 21.76 GB), memory-mapped from the NVMe ([owner](models/qwen4.md)).
- **Engine**: `avalon` = [freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` `fb78456b1`
  (0.8.0-dev build 12437, Qwen4 on the `qwen4exp` graph), own build with `scripts/build_engine.py`, Arch
  HIP runtime, FLASH_ATTN_EXT 22/22. [`ENGINES.md`](ENGINES.md).
- **Not measured on it**: coding suite and 240K retrieval (stage 5 skipped); `-ub` and MTP n sweeps
  (stage 4 stopped) — [stage 4-6 status](models/qwen4.md#stage-4-6-status-2026-12-06).
- Turning thinking off needs `chat_template_kwargs: {"enable_thinking": false}` in the request; without it
  Avalon answers HTTP 500 ("Conflicting thinking settings").

```bash
python3 scripts/launch.py            # default above; add --dry-run to print the command
```

### Inkling-2-Mini Huihui GSQ-RCO on Nib (`inkling2-mini-huihui-nib` / `262k-nib`, rollback)

- **Model**: `huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF`
  `GSQ-RCO/Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf` (rev `6d8e0e40`, sha256 `2c687e58…`,
  11.43 GB; layers 8–12 non-expert ablated to Q8_0), vision via Nib-Pack
  `mmproj-Inkling-2-Mini-Q8_0.gguf`. Optional max-speed alias `inkling2-mini-unbound-nib` uses the Unbound
  v3.1 attention graft on NVFP4-Mixed (17.63 GB, ~0.5–1.4 GiB free).
- **Engine**: `nib` = [Chromadera/nib](https://github.com/Chromadera/nib) `main` `1b74907` + PR #20
  `a533343` + thinking-cap patch
  ([`engine-patches/nib-reasoning-budget-80d96d0.patch`](../engine-patches/nib-reasoning-budget-80d96d0.patch)),
  Arch HIP runtime, DSpark, Quest sparse `--sparse-pages 224`, Q8_0 KV, `--ubatch 1024`. Rollback engine:
  `nib-80d96d0`. [`ENGINES.md`](ENGINES.md).
- **Numbers**: decode 114.1 / 109.7 / 97.5 / 98.0 tok/s, prefill 3,600 / 3,329 / 3,059 / 3,058 tok/s at
  7.8K / 33K / 138K / 259K; 16.60 GiB app VRAM with vision ON (~6.9 GiB free); GSM8K 47/48, needles 16/16
  ([owner](models/inkling-2-mini.md)).
- **Known engine defects**: `nib bench` crashes/hangs and `serve` without `--mtp` dies
  ([nib#1](https://github.com/Chromadera/nib/issues/1)); the Arch HIP runtime avoids the CachyOS
  `libamdhip64` crash ([install](sop/install.md#known-errors)); sparse cap 263,680 tokens.

### Other configured setups

| Setup | Alias / profile | State |
|---|---|---|
| Inkling-2-Mini Unbound v3.1 (NVFP4-Mixed) | `inkling2-mini-unbound-nib` / `262k-nib` | optional max speed: 121.2 / 115.9 / 115.6 / 116.4 tok/s, pp 3,391–4,150, GSM8K 48/48 ([owner](models/inkling-2-mini.md)) |
| Inkling-2-Mini uncensored (Abiray, Q8_0 dense) | `inkling2-mini-unc-q8d` / `262k-maya`, `315k-maya` | `maya` `hip-port` `f472e94`, paged E4M3 KV: 106.1 / 98.2 / 90.0 / 68.9 / 53.6 tok/s at 512–262K, GSM8K 187/192 ([owner](models/inkling-2-mini.md)) |
| Qwen3.8-27B abliterated (huihui) | `huihui-iq3s-mtp` / `262k-q8q51-mtp` | `hip-kvmix` = llama.cpp v0.9.0 + local `q8_0`/`q5_1` TILE patch; 22.12 GiB peak at 262K; its 240K and coding-suite numbers are the stock `qwen38-iq3s-mtp` reference ([owner](models/qwen38-27b.md)) |
| Qwen3.8-Flash-Next | — | parked: no set installed; cold experts read from the SSD at 2.6–12.8 tok/s ([SOP](sop/strata.md), [owner](models/strata-qwen-flash-next.md#current-state-2026-11-05)) |

### Shared host & harness policy

- **Power**: 272 W permanent cap (driver minimum; stock 303 W) — [`sop/power-cap.md`](sop/power-cap.md).
- **Harness**: one `local-262k` provider on `:8080` at 262,144 (plus optional window-named entries, e.g.
  `local-315k`), exposed to the tailnet via `tailscale serve` without a key ([`DECISIONS.md`](DECISIONS.md),
  2026-10-23). `check-sync.py` checks provider, port and window.

## Headline numbers

Default `qwen4-sc117-avalon` / `262k` on Avalon `fb78456b1`, 272 W cap
([stage 2](../results/20261206-qwen4-quant-gate/README.md)):

- decode **118.7 / 112.2 tok/s**, prefill **2,318 / 2,173 tok/s** at 33K / 259K prompt tokens;
- GSM8K **48/48**, needles **16/16** (2K-228K), **0/8** refusals;
- **19.6–20.5 GiB** card-wide at 262K, **3.5–4.4 GiB free**; KV `q8_0`/`q8_0` is 3,474 MiB
  ([stage 3](../results/20261206-qwen4-kv/README.md)).

## Flags and why

Settings of the default `262k` profile ([`models.toml`](../models.toml); the other setups' flags:
[`models/`](models/)):

| Setting | Why |
|---|---|
| `-c 262144` | Matches the `local-262k` harness provider; deepest measured depth 259K |
| `-ctk q8_0 -ctv q8_0` | KV 3,474 MiB at 262K, ~3.5 GiB free; `q8_0`/`q4_0` saves 640 MiB, decodes no faster, carries a published KLD cost ([stage 3](../results/20261206-qwen4-kv/README.md)) |
| `--spec-type draft-mtp --spec-draft-n-max 2` | MTP layer embedded in the file; n=2 is the maintainer's value (~10% over the engine default 4, [Avalon #93](https://github.com/freriadoc/Avalon/issues/93)); the local n sweep stopped with stage 4 |
| `--temp 1.0 --top-k 20 --min-p 0.0` | Qwen4 card: temp 1.0, top_k 20, top_p 0.95 (the engine default, so unset); `min_p 0.0` overrides the engine's 0.05 |
| `-fa on -np 1 -ngl all --ctx-checkpoints 10 --metrics` | `[defaults].flags`: FlashAttention on, one slot (requests queue), all layers on the GPU, 10 checkpoints for post-compaction prefill, metrics for session audits |
| `LD_LIBRARY_PATH` (Arch HIP) | Avoids the CachyOS `libamdhip64` startup SIGSEGV ([install](sop/install.md#known-errors)) |

## Open questions

- **Clean `-ub` sweep**: the 2026-12-06 one ran under a VAAPI video job and is not adoptable; rerun at the
  default `-b` on an idle host — [flags](../results/20261206-qwen4-flags/README.md).
- **MTP n on Qwen4** (1 / 2 / 3 / off, on a coding instruction): same stopped stage, n=2 stands on
  maintainer evidence — [qwen4.md](models/qwen4.md#stage-4-6-status-2026-12-06).
- **Coding suite and 240K retrieval on Qwen4**: stage 5 was skipped, so quality parity with the 27B
  (baseline 6/6) is unmeasured — [qwen4.md](models/qwen4.md#stage-4-6-status-2026-12-06).
- **Inkling quality beyond GSM8K**: coding suite (6 tasks) and 68-case 240K retrieval still not run —
  [`models/inkling-2-mini.md`](models/inkling-2-mini.md#comparison-plan-open).
- **Compaction threshold and presence penalty**: A/B waits on fixed coding-suite runs; checkpoints settled
  at 10 — [agent-traffic.md](measurements/agent-traffic.md#open-ab-tests).
- **KVMem**: not adopted until a real agent run —
  [kvmem.md](measurements/kvmem.md#kvmem-trial-round-2-and-final-round-2026-09-30-not-adopted).

## Next steps

Execution order: [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md).

1. Rerun the Qwen4 flag sweeps on an idle host: `-ub` at the default `-b`, then MTP n.
2. Run the coding suite and the 240K retrieval set on `qwen4-sc117-avalon`.
3. Confirm harness compaction in the next real session —
   [agent-traffic.md](measurements/agent-traffic.md#root-cause-speculative-compaction-on-the-local-slot-2026-10-03).
4. Confirm `think-cap` in the next real agent session on `262k-nib`; the bisect report to nib#1 waits for
   user OK — [cap](../results/20261125-nib-reasoning-budget/README.md).
5. 27B flag tuning stays paused; the engine queue resumes after the Qwen4 gates
   ([queue](ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29)).

## Current profile

Renamed to [Setups in use](#setups-in-use) on 2026-11-23; kept for older links.
