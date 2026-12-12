# Engine release: `amd-engine-6982072-sc117-vulkan-gfx1100`

Asset: `amd-engine-6982072-sc117-vulkan-gfx1100-linux-x64.tar.gz`
(sha256 `505fe6208e76d01d440102601b804010b9eecf3a77842b984d10c978dedfd62f`, 15,809,855 bytes).

This is the engine behind the launcher default since 2026-12-12 (`qwen4-sc117-amd` / `360k`),
[`docs/STATUS.md`](../../docs/STATUS.md), [`docs/ENGINES.md`](../../docs/ENGINES.md).

## What it is

[Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine) `6982072`
(MIT, Rust + hand-tuned GLSL/SPIR-V Vulkan RADV kernels for Qwen4-35B-A3B on RDNA3 `gfx1100`),
merged with all 17 SC117 GSQ-RCO patches from
[jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx) `5329fb2`
(`qwen4-35b-a3b-sc117/patches/0001..0017`, originally on `fdb3d1f`) plus our 4-line untiered-KV
`pf_stage` guard (`&& cache.tiered()` + `score_stride(cache.ctx)`).

Toolchain: `rustc 1.100.1`, `glslangValidator` 16.6.0, Mesa RADV `26.3.2-arch3.1`
(Vulkan 1.4.363). **Requires Mesa RADV >= 26.2.8** (FP16 cooperative matrix). No ROCm runtime.

## Contents

| File | Notes |
|---|---|
| `amd-engine-server` | 63,525,208 bytes, sha256 `b509fa12b70ff2a2750feb74cfeacdab3938e45e90815681e79711f8f7a34d0b` |
| `draft_vocab_es_q4x.u32` | 160 KiB Spanish+EN+Code 40,960-token draft shortlist, sha256 `77ef62c8a01758c4192cad7a0168754d80697a5ff5789b2303112b336cf77c39` |
| `BUILD.txt` | upstream refs, merged commit, toolchain, checks, both sha256 lines |
| `LICENSE` | upstream MIT license |
| `engine-patches/amd-engine-6982072-sc117-untiered.patch` | our untiered-KV `pf_stage` guard |
| `engine-patches/README.md` | patch-series conventions |

The server needs only `libgcc_s`, `libm`, `libc` and the system Vulkan loader: glslang-compiled
kernels are embedded, so the folder has no sidecar shaders or shared libraries.

## Install

1. Extract the folder anywhere on NVMe, e.g. `<engines_root>/amd-engine-6982072-sc117-vulkan-gfx1100`.
2. Point `[engines] amd-engine` in `local.toml` at it ([`local.example.toml`](../../local.example.toml)).
3. Keep `draft_vocab_es_q4x.u32` inside that folder: `scripts/manifest.py` passes
   `<engine>/draft_vocab_es_q4x.u32` when the file sits next to the binary, which is what the
   `qwen4-sc117-amd` profiles in `models.toml` expect. Without it the server refuses to start, so
   do not extract the binary alone.
4. `python3 scripts/launch.py qwen4-sc117-amd --profile 360k --dry-run` to check the command line.

## Verification (RX 7900 XTX, 24 GB, 272 W, 31.25 GiB RAM)

- `cargo test --workspace --release`: 0 failed.
- `verify_sc117_kernels`: 0 failures.
- `sc117_oracle_parity`: `mean_kl=3.251e-10`, `max_kl=1.500e-9`, `same_top=16/16`.
- Greedy `fib(n)` byte-identical to Avalon `bd30fae5f`.
- Headline numbers for the default profile: prose 179–190 / code 211–260 tok/s out to 337K,
  Spanish RULER 80/80 (32K–330K), 20/20 needles to 335K, 99.99% 160K cache restore in 0.46 s,
  360,448 context with 2,585 MiB VRAM free
  ([`README.md`](README.md), [`docs/STATUS.md`](../../docs/STATUS.md)).

## Known limitations

- **Merge resolutions are not published.** `BUILD.txt` records `merged_commit:
  be7dd6f02a8fcfa875e2413206949ca73ff647f2` of the merged local tree; the 14 conflicting Rust files
  of the 17-patch series against `6982072` were resolved by hand and that merged tree is not in this
  repository. Reproducing a byte-identical build therefore means redoing that merge; the upstream
  patch series and the build command are pinned, the resolutions are not. Tracked as follow-up work.
- **Embedded cargo registry paths.** The binary carries 1,626 absolute cargo-registry source paths
  (`~/.cargo/registry/...`): panic locations of vendored crates compiled into `.rodata`. No build directory, no
  checkout path and no credential is embedded, and stripping cannot remove string literals. The
  published sha256 is the exact binary every number above was measured on.
- `local.toml` and weights stay local; only the engine and its patches ship here.
