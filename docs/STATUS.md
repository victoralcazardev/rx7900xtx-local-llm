# Status

The setups documented side by side, their headline numbers, flag rationale and what is open. Other
docs link here instead of repeating them.

**Scope.** Current state only; each open question or next step is one line linking its owner
([`STYLE.md`](STYLE.md) §8). Budget: 1,000 words. Tried and not adopted: [`TRIED.md`](TRIED.md);
planned engine trials: [`ENGINES-EXPERIMENTS.md`](ENGINES-EXPERIMENTS.md).

## Setups in use

`scripts/launch.py` falls back to `inkling2-mini-huihui-nib` / `262k-nib` (262,144 context),
adopted on 2026-12-01 over `inkling2-mini-unbound-nib` (optional max-speed NVFP4 alias) and
`maya-ik2` (fallback) ([`DECISIONS.md`](DECISIONS.md)).

### Inkling-2-Mini Huihui GSQ-RCO on Nib (`inkling2-mini-huihui-nib` / `262k-nib`, default)

- **Model**: official `huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF`
  `GSQ-RCO/Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf` (rev `6d8e0e40`, sha256 `2c687e58…`,
  11.43 GB; layers 8–12 non-expert ablated to Q8_0), vision via Nib-Pack
  `mmproj-Inkling-2-Mini-Q8_0.gguf`. Optional max-speed alias `inkling2-mini-unbound-nib` uses the
  Unbound v3.1 attention graft on NVFP4-Mixed (17.63 GB, ~0.5–1.4 GiB free).
- **Engine**: `nib` = [Chromadera/nib](https://github.com/Chromadera/nib) `main` `1b74907` + PR #20
  `a533343` (WMMA prefill rebalance; 9/9 kernel suites) + thinking-cap patch
  ([`engine-patches/nib-reasoning-budget-80d96d0.patch`](../engine-patches/nib-reasoning-budget-80d96d0.patch)),
  Arch HIP runtime, DSpark (`mtp.safetensors`), Quest sparse `--sparse-pages 224`, Q8_0 KV,
  `--ubatch 1024`. Rollback: `nib-80d96d0`. [`ENGINES.md`](ENGINES.md).
- **Known engine defects**: `nib bench` crashes/hangs and `serve` without `--mtp` dies
  ([nib#1](https://github.com/Chromadera/nib/issues/1)); CachyOS `libamdhip64` crashes avoided by
  launcher ([install](sop/install.md#known-errors)); sparse cap is 263,680 tokens (never run PR #18
  above 262K on a shared desktop: 524K reset the GPU).

```bash
python3 scripts/launch.py            # default above; add --dry-run to print the nib command
```

### Inkling-2-Mini uncensored on `maya-ik2` (`inkling2-mini-unc-q8d` / `262k-maya` and `315k-maya`, fallback)

- **Model**: Abiray Inkling-2-Mini-Uncensored `IQ4_NL` (13.90 GB) with head and 176 non-expert
  matrices re-typed to Q8_0 (15.4 GB, `results/20261123-inkling-round/raw/retype_q8.py`). Text only.
- **Engine**: `maya` = `maya-inkling-mini` `hip-port` `f472e94` (rollback `2b31ffeaa`), paged E4M3
  KV (`IK2_KV=fp8`, `IK2_PAGED_KV=1`), `--chunk 2048`, `ROCBLAS_TENSILE_LIBPATH`.
- **Numbers** (`ik2_bench.py`, 272 W cap): decode 106.1 / 98.2 / 90.0 / 68.9 / 53.6 tok/s at
  512 / 8K / 32K / 128K / 262K; prefill 2,276 / 3,429 / 2,960 / 1,929 / 1,298 tok/s; 22,029 MiB
  device VRAM; GSM8K 187/192 ([owner](models/inkling-2-mini.md)).

### Qwen3.8-27B abliterated on llama.cpp `hip-kvmix` (`huihui-iq3s-mtp` / `262k-q8q51-mtp`)

`hip-kvmix` = llama.cpp v0.9.0 + local `q8_0`/`q5_1` TILE patch. 22.12 GiB peak at 262K,
50.6 / 166.8 / 43.1 tok/s essay/copy/code at 64K; 240K/quality numbers belong to the stock GSQ-RCO
reference (`qwen38-iq3s-mtp`). Launch: `python3 scripts/launch.py huihui-iq3s-mtp`; details:
[`models/qwen38-27b.md`](models/qwen38-27b.md).

### Qwen3.8-Flash-Next on Strata (runs; no set installed here)

Runs on one 24 GB card with experts streamed from host RAM/SSD; on this 32 GiB host cold experts
read from SSD (2.6–12.8 tok/s), measuring storage, not Strata. Every file must sit on NVMe
([SOP](sop/strata.md), [history](models/strata-qwen-flash-next.md#current-state-2026-11-05)).

### Shared host & harness policy

- **Power**: 272 W permanent cap (driver minimum; stock 303 W) — [`sop/power-cap.md`](sop/power-cap.md).
- **Harness**: one `local-262k` provider on `:8080` at 262,144 (plus optional window-named entries,
  e.g. `local-315k`), exposed to the tailnet via `tailscale serve` without a key
  ([`DECISIONS.md`](DECISIONS.md), 2026-10-23). `check-sync.py` checks provider, port and window.

## Headline numbers

Inkling-2-Mini on Nib `1b74907` + PR #20 (`--ubatch 1024`, `--sparse-pages 224`, 272 W cap,
[round](../results/20261201-huihui-gsqrco-tintero-nib/README.md)):

- **Default (`inkling2-mini-huihui-nib`, IQ3_S)**: decode **114.1 / 109.7 / 97.5 / 98.0 tok/s**,
  prefill **3,600 / 3,329 / 3,059 / 3,058 tok/s** at 7.8K / 33K / 138K / 259K; **16.60 GiB** app
  VRAM with vision ON (**~6.9 GiB free**); GSM8K **47/48** (0 truncated), needles **16/16**
  (~41K/~164K), 0 real refusals.
- **Optional max-speed (`inkling2-mini-unbound-nib`, NVFP4)**: decode **121.2 / 115.9 / 115.6 / 116.4
  tok/s**, prefill **4,150 / 3,833 / 3,453 / 3,391 tok/s** (+6.2–8.5% pp over `80d96d0`); GSM8K
  **48/48**.

## Flags and why

Settings of the default `262k-nib` profile (`maya-ik2` flags: [`models/inkling-2-mini.md`](models/inkling-2-mini.md);
Qwen3.8-27B flags: [`models/qwen38-27b.md`](models/qwen38-27b.md)):

| Setting | Why |
|---|---|
| `-c 262144`, `--kv-quant q8_0` | Native context matching `local-262k`; near-lossless KV within VRAM budget |
| `--sparse-pages 224`, `--ubatch 1024` | Quest sparse attention keeps decode flat (~98–116 tok/s) to 259K; `--ubatch 1024` feeds PR #20 WMMA prefill |
| `--mtp` (`mtp.safetensors`) | Required by Nib (`serve` without `--mtp` dies, nib#1) and drives DSpark speculative decode |
| `temp 1.0`, `min_p 0.0`, `top_k 256` | Base card sets `temp 1.0`; `min_p 0.0` overrides default; `top_k 256` is the Nib verifier deviation ([`DECISIONS.md`](DECISIONS.md)) |
| `--reasoning-budget 4096` | Local patch caps thinking loops (3/8 refusal prompts hit 4,096 tokens at `temp=0`); Nib ignores penalties |
| `LD_LIBRARY_PATH` (Arch HIP) | Avoids CachyOS `libamdhip64` startup SIGSEGV ([install](sop/install.md#known-errors)) |

## Open questions

- **Inkling quality beyond GSM8K**: coding suite (6 tasks) and 68-case 240K retrieval not yet run —
  [`models/inkling-2-mini.md`](models/inkling-2-mini.md#comparison-plan-open).
- **Compaction threshold and presence penalty**: A/B waits on fixed coding-suite runs; checkpoints
  settled at 10 — [agent-traffic.md](measurements/agent-traffic.md#open-ab-tests).
- **KVMem**: not adopted until a real agent run —
  [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md#kvmem-trial-round-2-and-final-round-2026-09-30-not-adopted).

## Next steps

Execution order and gates: [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md). 27B flag tuning stays
paused until Qwen4 ([`DECISIONS.md`](DECISIONS.md)).

1. Run the coding suite and 68-case retrieval set on Inkling.
2. Confirm harness compaction change in the next real session —
   [agent-traffic.md](measurements/agent-traffic.md#root-cause-speculative-compaction-on-the-local-slot-2026-10-03).
3. Confirm `think-cap` in the next real agent session on `262k-nib`; bisect report to nib#1 waits
   for user OK — [cap](../results/20261125-nib-reasoning-budget/README.md).
4. Finish remaining Inkling engine queue items (full Unbound v3) —
   [queue](ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29).
5. Qwen4 day-one bring-up, gated by coding suite (27B baseline 6/6) —
   [checklist](sop/new-model.md#qwen4-day-one-checklist).

## Current profile

Renamed to [Setups in use](#setups-in-use) on 2026-11-23; kept so older links resolve.
