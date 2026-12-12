# Repository snapshot 2026-12-12

`main` at this tag. Default promotion commit: `31790a30e68d71ecd3cffdafe0e5c2f46b03e11f`; the
release record, the engine-release notes and a quick-start fix follow it in the same tag.

**New default setup:** Qwen4-35B-A3B SC117 abliterated (GSQ-RCO `IQ3_XXS` + MTP, 15.54 GB) on
**`AMD-XTX-Qwen4-Engine` `6982072`** + the 17 SC117 patches (`7900-xtx` `5329fb2`) + our untiered-KV
guard, Rust + Vulkan RADV, **360,448 context**, `q8`/`q8` KV, RAM-protected vision, custom
Spanish+EN+Code draft shortlist. Alias `qwen4-sc117-amd`, profile `360k`.

`qwen4-sc117-avalon` / `262k` (ROCm 10.2, also the runtime `--lora` path) and
`inkling2-mini-huihui-nib` / `262k-nib` stay as rollbacks.

## Headline numbers (RX 7900 XTX, 24 GB, 272 W, 31.25 GiB RAM)

| Metric | 33K | 259K | 337K |
|---|---:|---:|---:|
| Decode, prose / code (tok/s) | 178.9 / 259.5 | 188.4 / 211.1 | 190.3 / 257.8 |
| Prefill, prose / code (tok/s) | 4,119 / 4,274 | 4,349 / 4,342 | 4,221 / 4,247 |

Coding suite **6/6** in 191 s (1.64x vs. Avalon 26bffaeb4) · Spanish RULER **80/80** (32K-330K,
326 tok/s at 330K) · needles **20/20** to 335K · 160K cache restore **99.99%** in **0.46 s** ·
warm load **5.5 s** · **2,585 MiB** free VRAM at 360k · +52-87% decode vs. the Avalon rollback.

## Engine release

Engine binaries: [release `amd-engine-6982072-sc117-vulkan-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/amd-engine-6982072-sc117-vulkan-gfx1100)
(`Latest`), asset sha256 `505fe6208e76d01d440102601b804010b9eecf3a77842b984d10c978dedfd62f`
([notes](engine-release-notes.md)). Needs Mesa RADV >= 26.2.8; no ROCm runtime for the default.

## Verification

- `cargo test --workspace --release` 0 failed; `verify_sc117_kernels` 0 failures;
  `sc117_oracle_parity` `mean_kl=3.251e-10`, `same_top=16/16`; greedy `fib(n)` byte-identical to
  Avalon `bd30fae5f`.
- Repository: `python3 scripts/check-repo.py` OK, `python3 -m unittest discover -s tests` 365 tests
  OK, `python3 scripts/check-sync.py` OK, CI green on the push to `main`.

## Pinned docs

[`README.md`](https://github.com/victoralcazardev/rx7900xtx-local-llm/blob/v2026.12.12/README.md) ·
[`docs/STATUS.md`](https://github.com/victoralcazardev/rx7900xtx-local-llm/blob/v2026.12.12/docs/STATUS.md) ·
[`docs/ENGINES.md`](https://github.com/victoralcazardev/rx7900xtx-local-llm/blob/v2026.12.12/docs/ENGINES.md) ·
[full run](https://github.com/victoralcazardev/rx7900xtx-local-llm/blob/v2026.12.12/results/20261212-qwen4-amd-engine-vulkan/README.md).

No engine binaries are attached to this snapshot; download them from the engine release above.
