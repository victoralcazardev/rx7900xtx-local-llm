# Engines: llama.cpp builds for the RX 7900 XTX (gfx1100)

Inventory of llama.cpp `llama-server` builds used on this GPU, with pinned versions and SHA256 so
a build can be verified or reproduced. Windows engines and NVIDIA/CUDA engines are not measured or
inventoried in this repository (Windows is documented best-effort: [`hardware/windows.md`](hardware/windows.md)) — see `docs/measurements/engines.md` for the performance research behind these
choices (Vulkan vs. ROCm, why single-backend binaries only).

All builds are llama.cpp **`b11160`** (commit `70c4e1582`) unless noted otherwise. SHA256 is of the
`llama-server` executable itself. **Note on identical hashes**: these builds use
`-DGGML_BACKEND_DL=ON` — `llama-server` is a thin front-end that loads the actual backend
(`libggml-hip.so`, `libggml-cpu-*.so`, ...) at runtime. Builds that only differ in a backend-library
patch (e.g. `kvmix` vs. `kvmix-vec4`, which only touches `ggml/src/ggml-cuda/fattn.cu`) or in the
llama.cpp source tree but not the front-end code can therefore share the exact same `llama-server`
hash — the difference lives in the shared library, not the file hashed here.

| Engine folder | Status | Commit / build | SHA256 (`llama-server`) |
|---|---|---|---|
| `amd-engine-6982072-sc117-vulkan-gfx1100` | **Current (default)** (`amd-engine` in `local.toml`, launcher default since 2026-12-12 for `qwen4-sc117-amd` / `360k` & `262k`; Rust + Vulkan RADV, +52–87% decode vs. Avalon, 6/6 coding in 191 s, 20/20 needles to 335K, [results](../results/20261212-qwen4-amd-engine-vulkan/README.md)) | [Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine) `6982072` + [jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx) `5329fb2` 17 SC117 patches + [`amd-engine-6982072-sc117-untiered.patch`](../engine-patches/amd-engine-6982072-sc117-untiered.patch) (`rustc 1.100.1`, `glslang 16.6.0`, Mesa `26.3.2`) | `b509fa12b70ff2a2750feb74cfeacdab3938e45e90815681e79711f8f7a34d0b` (`amd-engine-server`; `draft_vocab_es_q4x.u32` `77ef62c8a01758c4192cad7a0168754d80697a5ff5789b2303112b336cf77c39`) |
| `avalon-26bffaeb4-rocm102-linux-rocm-gfx1100` | **Rollback** (`avalon` in `local.toml`, launcher default 2026-12-10 to 2026-12-12 for `qwen4-sc117-avalon` / `262k`; speed parity with `bd30fae5f`, 16/16 needles, coding 6/6, [A-B-A](../results/20261210-qwen4-avalon-main-b7/README.md)) | [freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` `26bffaeb4` (`26bffaeb466520c8a93b0e78d8604aead5e8c0eb`, 0.8.0-dev build 12475) | `c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` |
| `avalon-bd30fae5f-rocm102-linux-rocm-gfx1100` | **Rollback (ROCm 10.2)** (launcher default 2026-12-08 to 2026-12-10 for `qwen4-sc117-avalon` / `262k`; beats `2526ed9b4` across all 8 A-B-A cells, 16/16 needles, [A-B-A](../results/20261208-avalon-rdna3-update/README.md)) | [freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` `bd30fae5f` (`bd30fae5f2e1fe0d78cf3c3aba694ccdc6b8fbfe`, 0.8.0-dev build 12446), own HIP-only build with side-by-side rootless ROCm 10.2.0 (`therock-dist-linux-gfx110X-all-10.2.0.tar.gz`, HIP `7.17.26434-0000000`, AMD clang 24 `bdc35841c9`), `FLASH_ATTN_EXT` 22/22 PASS, `GATED_DELTA_NET` 98/98 PASS (default & `C64/F16/O16`), pure ROCm 10.2 runtime | `c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` (`libggml-hip.so` `043462d3c3b994c5651411e98a406f5aa3690a225a2c5c1c0bab9f9a48cc7727`) |
| `avalon-2526ed9b4-rocm102-linux-rocm-gfx1100` | **Rollback (ROCm 10.2)** (launcher default 2026-12-07 to 2026-12-08 for `qwen4-sc117-avalon` / `262k`; beats `fb78456b1` in A-B-A and wins the 3-engine shootout, [A-B-A](../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md), [quality](../results/20261207-qwen4-quality/README.md), [shootout](../results/20261208-qwen4-3engine-shootout/README.md)) | [freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` `2526ed9b4` (`2526ed9b4faa39dc1f18f681b567606d93229050`, 0.8.0-dev build 12442), own HIP-only build with side-by-side rootless ROCm 10.2.0 (`therock-dist-linux-gfx110X-all-10.2.0.tar.gz`, HIP `7.17.26434-0000000`, AMD clang 24 `bdc35841c9`), `FLASH_ATTN_EXT` 22/22 PASS, pure ROCm 10.2 runtime (no `libamdhip64.so.7` symlink) | `c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` (`libggml-hip.so` `4a5edd02d72da89c767a8a781f9e9181572f2ea3ab87fe5f925cc0543902602a`) |
| `avalon-fb78456b1-linux-rocm-gfx1100` | **Rollback (ROCm 10.1)** (launcher default 2026-12-06 to 2026-12-07; won the 2026-12-06 engine screen, [results](../results/20261206-qwen4-engine-screen/README.md)) | [freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` `fb78456b1` (0.8.0-dev build 12437, newer than tag `qwen4-fixes-2026-12-05` = `ebeae3fda`), own build with `scripts/build_engine.py`, `GGML_CUDA_FA_QUANTS` including K `q8_0` + V `q4_0`, FLASH_ATTN_EXT 22/22 | `c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` |
| `llama-b11160-bin-ubuntu-rocm-10.0-x64` | **Current** (`hip` in `local.toml`) | b11160 / `70c4e1582`, official CI | `8c98a329346088d0cdd03195ae5864e29c9a8b11fc293397a723f8730e9492dc` |
| `llama-b11160-bin-ubuntu-vulkan-x64` | Reference (2-3.5x slower on generation here; still 1.2-1.6x slower with the memory clock pinned, see `docs/measurements/engines.md`) | b11160 / `70c4e1582`, official CI | `ddb272c01521fc81c14ae430a944cd52d8db9c7d237e1b90f77d0b2f33a2c012` |
| `llama-v0.9.0-pr30792q51-linux-rocm10-gfx1100-kvmix` | **Current** (`hip-kvmix` in `local.toml`, since 2026-11-05, operator choice against a -4.6% decode screen at 64K, [results](../results/20261105-huihui-iq3s-262k/README.md)); published release below | v0.9.0 / `cd959ba` + local `pr30792-q5_1.patch`, own build (recipe below) | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `523395ca9d4af53609d2a443c302b1e33e2a41560f5f0fdc8cdd4f2dffb47f63`) |
| `llama-b11846-pr30792q51-linux-rocm10-gfx1100-kvmix` | Superseded `hip-kvmix` (2026-10-24 to 2026-11-05); published release [`engine-b11846-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11846-rocm10-gfx1100-kvmix), [archived recipe](archive/engines-builds-2026.md#llama-b11846-pr30792q51-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-2026-10-24-to-2026-11-05-rollback) | b11846 / `1a24df1` + local `pr30792-q5_1.patch` kernel hunks | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `6ae92a82ad656b4d02ce9ef621a8034d384f496846bc9134cbefecbbebbf3878`) |
| `llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix` | Superseded `hip-kvmix` (2026-10-06 to 2026-10-18); published release [`engine-b11454-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11454-rocm10-gfx1100-kvmix), [archived recipe](archive/engines-builds-2026.md#llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-2026-10-06-to-2026-10-18-rollback) | b11454 / `462524043` + PR #29509 | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `1cf9a51f5cf92a302f306e74752bbc456a54228e43e2262fd1a9f5a5e7d8d575`) |
| `llama-b11371-linux-rocm10-gfx1100-kvmix` | Older `hip-kvmix` (adopted 2026-10-03); published release [`engine-b11371-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11371-rocm10-gfx1100-kvmix) stays downloadable, [archived recipe](archive/engines-builds-2026.md#llama-b11371-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-adopted-2026-10-03-superseded) | b11371 / `99b9548`, own build | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `98ee4acd09bb15ff97994790148c0593fb7a63ac617dec3d517b9d2a73a38557`) |
| `llama-b11160-linux-rocm10-gfx1100-kvmix` | Oldest `hip-kvmix` (adopted until 2026-10-03); published release [`engine-b11160-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11160-rocm10-gfx1100-kvmix) pinned by the local-ai-registry recipe, [archived recipe](archive/engines-builds-2026.md#llama-b11160-linux-rocm10-gfx1100-kvmix-previous-hip-kvmix-engine) | b11160 / `70c4e1582`, own build | `3d8565952bcd74cd4e0d3be3a56221619c25da6176d3716972b75b1cc0a34128` |

## Build recipes

The own `hip-kvmix` recipes below are what [`scripts/build_engine.py`](../scripts/build_engine.py)
runs in one command: clone a ref, apply the versioned patches of
[`engine-patches/`](../engine-patches/README.md), configure and build with these flags, copy the
result into a new engine folder, add the `libamdhip64.so.7` symlink and run the op tests
([`sop/update-engine.md`](sop/update-engine.md#build-a-new-engine)). The script is the current
source of the flags; the sections below record each build's history and the flags that build used.
Recipes of superseded, deleted or retired builds and engines are in
[`archive/engines-builds-2026.md`](archive/engines-builds-2026.md).

### `amd-engine-6982072-sc117-vulkan-gfx1100` (current default `amd-engine`, 2026-12-12)

Not llama.cpp: [Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine)
`master` `6982072` (MIT, Rust + hand-tuned GLSL/SPIR-V Vulkan RADV kernels dedicated to
Qwen4-35B-A3B on RDNA3 `gfx1100`), merged with all 17 SC117 GSQ-RCO patches from
[jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx) `5329fb2`
(`qwen4-35b-a3b-sc117/patches/0001..0017`, originally on `fdb3d1f`) plus our 4-line untiered-KV
guard ([`engine-patches/amd-engine-6982072-sc117-untiered.patch`](../engine-patches/amd-engine-6982072-sc117-untiered.patch)).
Built with `rustc 1.100.1`, `glslangValidator 16.6.0`, Mesa RADV `26.3.2-arch3.1` (Vulkan 1.4.363;
requires Mesa RADV ≥ 26.2.8 for FP16 cooperative matrix). No ROCm runtime needed.

- **Build command:** apply patches `0001..0017` onto `fdb3d1f`, merge `6982072`, apply
  `amd-engine-6982072-sc117-untiered.patch`, then
  `cargo build --release --locked --bin amd-engine-server --example draft_vocab --example verify_sc117_kernels --example sc117_oracle_parity`.
- **Checks:** `cargo test --workspace --locked --release` (0 failed); `verify_sc117_kernels`
  (`failures=0`); `sc117_oracle_parity` (`mean_kl=3.251e-10`, `max_kl=1.500e-9`, `same_top=16/16`);
  greedy `fib(n)` exact byte match vs. Avalon `bd30fae5f`.
- **SHA-256:** `amd-engine-server` `b509fa12b70ff2a2750feb74cfeacdab3938e45e90815681e79711f8f7a34d0b`;
  Spanish+EN+Code 40,960-token draft shortlist `draft_vocab_es_q4x.u32` (built with
  `draft_vocab --q4x --size 40960 --prior 24000`, 99.14% held-out ES coverage vs. 65.17% stock)
  `77ef62c8a01758c4192cad7a0168754d80697a5ff5789b2303112b336cf77c39`.
- **Prebuilt download** (published 2026-12-12, `Latest`): GitHub release
  [`amd-engine-6982072-sc117-vulkan-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/amd-engine-6982072-sc117-vulkan-gfx1100),
  `amd-engine-6982072-sc117-vulkan-gfx1100-linux-x64.tar.gz`, sha256
  `505fe6208e76d01d440102601b804010b9eecf3a77842b984d10c978dedfd62f` (server +
  `draft_vocab_es_q4x.u32` + `BUILD.txt` + `LICENSE` + `engine-patches/`; no `RPATH`, no ROCm runtime,
  only `libc`/`libm`/`libgcc_s` plus the system Vulkan loader; [notes](../results/20261212-qwen4-amd-engine-vulkan/engine-release-notes.md)).
  The 14 Rust merge resolutions of the SC117 series are not published, so a byte-identical rebuild
  means redoing that merge. Rollback is `avalon-26bffaeb4-rocm102-linux-rocm-gfx1100`
  (`qwen4-sc117-avalon` / `262k`).

### `avalon-26bffaeb4-rocm102-linux-rocm-gfx1100` (rollback `avalon` engine, 2026-12-10 to 2026-12-12)
**Prebuilt download** (published 2026-12-10): GitHub release
[`avalon-26bffaeb4-rocm10.2-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/avalon-26bffaeb4-rocm10.2-gfx1100),
`avalon-26bffaeb4-rocm10.2-gfx1100-linux-x64.tar.gz`, sha256
`1e857cfd9727c7654cb55546eaec0cdc412a255b23a4cb5e33781abd634d2089` (`RUNPATH` `$ORIGIN`, staged
`libggml-hip.so` `2c70c6fd5555d7b16040cbcf424458fc7acfec6297168541c32aec14182fefc3`; no ROCm runtime bundled).

[freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` commit `26bffaeb4`
(`26bffaeb466520c8a93b0e78d8604aead5e8c0eb`, `0.8.0-dev` build `12475`), same toolchain, flags and
`scripts/build_engine.py` recipe as `bd30fae5f` below (no local patches, no `libamdhip64` symlink,
11.7 min build). Checks: `FLASH_ATTN_EXT` 22/22 PASS. SHA-256: `llama-server`
`c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` (same thin front-end),
`libggml-hip.so` `112209bae1b720868b70960b73eeac74677d77fb53d70e8b0255097466639d66`. Adds 28 commits
over `bd30fae5f` (multi-slot, RDNA2, CUDA and DFlash work; the #124 elided-release wedge fix; MTP
draft-vocabulary cut `--spec-draft-vocab` for a separate `-md` head). A-B-A vs. bracketing `bd30fae5f`
is a speed tie (pp -0.56/+0.28/-0.24/-0.26%, tg +1.73/+0.48/-3.13/-6.32% at prose/code 33K/259K, inside
the 7–10% A1↔A2 code tg spread), greedy identical, 16/16 needles, 3,288 MiB free VRAM; coding suite
6/6, 80K→137K growing single-slot session 8/8, 10-cycle `--cache-ram` restore soak ≥97.67%
([write-up](../results/20261210-qwen4-avalon-main-b7/README.md)). Avalon #136 (degenerate output after
a full RAM-cache restore with MTP, gfx1200) is open and unfixed here and in `bd30fae5f`; not reproduced
on gfx1100. No prebuilt release yet (deferred). Rollback: `bd30fae5f` below.

### `avalon-bd30fae5f-rocm102-linux-rocm-gfx1100` (rollback `avalon` engine, 2026-12-08 to 2026-12-10)

[freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` commit `bd30fae5f`
(`bd30fae5f2e1fe0d78cf3c3aba694ccdc6b8fbfe`, `0.8.0-dev` build `12446`), HIP-only build targeting
`gfx1100` with a side-by-side rootless ROCm 10.2.0 distribution
(`therock-dist-linux-gfx110X-all-10.2.0.tar.gz`, HIP `7.17.26434-0000000`, AMD clang 24
`bdc35841c9`, cmake 4.5.1, no local patches, 8.7 min build). Checks: `FLASH_ATTN_EXT` 22/22 PASS,
`GATED_DELTA_NET` 98/98 PASS in both default and
`GGML_CUDA_GDN_C64=1 GGML_CUDA_GDN_F16=1 GGML_CUDA_GDN_O16=1` modes. Runtime: pure ROCm 10.2
runtime libraries with **no** `libamdhip64.so.7` symlink to Arch's ROCm 10.1 package. SHA-256:
`llama-server` `c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` (same thin
`-DGGML_BACKEND_DL=ON` front-end as `2526ed9b4` and `fb78456b1`), `libggml-hip.so`
`043462d3c3b994c5651411e98a406f5aa3690a225a2c5c1c0bab9f9a48cc7727`. Adds four commits over
`2526ed9b4` (`09af32eb0`, `e9062da17`, `c06045752`, `bd30fae5f`) and beats bracketing `2526ed9b4`
controls across all 8 A-B-A cells (+8.39%/+3.30% prose pp, +4.30%/+5.13% prose tg, +5.74%/+1.61%
code pp, +8.85%/+2.46% code tg; +4.97% mean), with bit-identical greedy parity, 16/16 needles
(2K–240K), and 3,433 MiB free VRAM ([A-B-A](../results/20261208-avalon-rdna3-update/README.md));
opt-in `GDN C64/F16/O16` is rejected (-11.36%/-4.13% code tg). **Prebuilt download** (published
2026-12-08): GitHub release
[`avalon-bd30fae5f-rocm10.2-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/avalon-bd30fae5f-rocm10.2-gfx1100),
`avalon-bd30fae5f-rocm10.2-gfx1100-linux-x64.tar.gz`, sha256
`01906452549dba489593943fcafdfeb29218ad37c63bc7a6c4af1feb47f4cee1` (`RUNPATH` `$ORIGIN`, so the
staged `libggml-hip.so` is `1511178cf32fd1ef48d0e00c786ec366671f291bb51010ac222fb482fe35fc9d`; no ROCm
runtime bundled: provide ROCm 10.2.0 via `LD_LIBRARY_PATH` or `/opt/rocm/lib`). Rollbacks:
`avalon-2526ed9b4-rocm102-linux-rocm-gfx1100` (ROCm 10.2) and
`avalon-fb78456b1-linux-rocm-gfx1100` (ROCm 10.1).

### `avalon-2526ed9b4-rocm102-linux-rocm-gfx1100` (rollback `avalon` engine, 2026-12-07 to 2026-12-08)

[freriadoc/Avalon](https://github.com/freriadoc/Avalon) `main` commit `2526ed9b4`
(`2526ed9b4faa39dc1f18f681b567606d93229050`, `0.8.0-dev` build `12442`), HIP-only build targeting
`gfx1100` with a side-by-side rootless ROCm 10.2.0 distribution
(`therock-dist-linux-gfx110X-all-10.2.0.tar.gz`, HIP `7.17.26434-0000000`, AMD clang 24
`bdc35841c9`). Checks: `FLASH_ATTN_EXT` 22/22 PASS. Runtime: uses the pure ROCm 10.2 runtime
libraries directly with **no** `libamdhip64.so.7` symlink to Arch's ROCm 10.1 package. SHA-256:
`llama-server` `c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` (same thin
`-DGGML_BACKEND_DL=ON` front-end as `fb78456b1`), `libggml-hip.so`
`4a5edd02d72da89c767a8a781f9e9181572f2ea3ab87fe5f925cc0543902602a`. Beats rollback
`avalon-fb78456b1-linux-rocm-gfx1100` (ROCm 10.1) in A-B-A (+9.7%/+6.1% prefill, +9.9%/+2.7% decode,
-848 MiB peak VRAM, 50/50 multi-turn cache soak, 186/192 GSM8K;
[A-B-A](../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md)), clears Stage 5 (6/6 coding
suite + 60/60 240K Spanish RULER; [quality](../results/20261207-qwen4-quality/README.md)), and runs
0-VRAM CPU vision (`--no-mmproj-offload`; [vision](../results/20261208-qwen4-vision/README.md)).

### Official binaries (`bin-ubuntu-rocm-10.0-x64`, `bin-ubuntu-vulkan-x64`)

Prebuilt CI artifacts from the `ggml-org/llama.cpp` GitHub release for build `b11160`. No local
build recipe — downloaded as-is. Runtime dependency: the ROCm binary uses the system's installed
ROCm runtime libraries (ROCm 7.2.4 packages until 2026-11-17, 10.1 since) unless a newer runtime is
provided on the library path. Since 2026-11-22 the `kvmix` engine folders carry a `libamdhip64.so.7`
symlink to Arch's generic 10.1 build: CachyOS's x86-64-v3 build crashes every HIP engine at start
([`sop/install.md`](sop/install.md#known-errors)). Own builds use the system toolchain via
`hipconfig` (ROCm 10.1 since 2026-11-17).

### `llama-v0.9.0-pr30792q51-linux-rocm10-gfx1100-kvmix` (current `hip-kvmix` engine, 2026-11-05)

llama.cpp tag v0.9.0 (commit `cd959ba`, `--version` `0.9.0-dev (build 1)`), 313 commits after b11846, same
recipe and patches as b11846 ([archived recipe](archive/engines-builds-2026.md#llama-b11846-pr30792q51-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-2026-10-24-to-2026-11-05-rollback);
`tests-kvmix-cases.patch` offsets 325 and 410; `pr30792-q5_1.patch` clean; PR #30792 still open). `--help` adds only `--models-memory-margin`. FA Qwen-shape cases 30/30 OK.
At 64K fill: decode -4.6% on identical greedy text, prefill -2.2%, same VRAM
([results](../results/20261105-huihui-iq3s-262k/README.md)). Adopted by operator choice as the latest release despite that screen.

**Prebuilt download** (published 2026-11-23): GitHub release
[`engine-v0.9.0-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-v0.9.0-rocm10-gfx1100-kvmix),
`llama-v0.9.0-pr30792q51-sigterm-rocm10-gfx1100-kvmix-linux-x64.tar.gz`, sha256
`a24c7aa6c472db89f9815aeb304488b74ff3189cc1d5d523991ab0e441983de0` (`libggml-hip.so`
`f8370f3271403eaf7759d7f585d2c944048dae90762487572ff9984464528304`, `libllama-server-impl.so`
`6abd77ae452cb9bddd8b2725ce046d59129dcb93bf85cdf455a7fd25da06cb85`). The archive adds the local
`server-sigterm-watchdog.patch` (alarm(15) after the first SIGINT/SIGTERM, `_exit` on the second),
which is why `libllama-server-impl.so` was rebuilt on 2026-11-08 after a shutdown hang; not
separately measured. The `libllama-server-impl.so` hash in the table above is that pre-patch build,
so a local folder and the release asset differ only in that library. Not in v0.9.0: #30137 (ref-counted checkpoints) and #31660 (MTP conv snapshots), both
merged on 2026-11-05 after the tag; #30141 (MTP hidden state save/restore) is in.

### `nib` (Inkling-2-Mini only, launcher fallback since 2026-11-25)

**Engine in use since 2026-12-01: `main` `1b74907e` + PR #20 `a533343a` + thinking-cap patch**
([`engine-patches/nib-reasoning-budget-80d96d0.patch`](../engine-patches/nib-reasoning-budget-80d96d0.patch),
sha256 `c5b55be210abb27c8b88b319ed981f52326213f7bbcae48d64786e6ab454c867`), built with system ROCm 10.1 (`Clang 24.0.0`,
`-DCMAKE_BUILD_TYPE=Release -DGPU_TARGET=gfx1100`): `nib` sha256
`cbbd93a236fb1d9da397aea6986b0dab9e01b631cc404330cb2ce361169838d9`, `nib_kernel_test` sha256
`4926916614e5b1aa9e68c3fec2a63489ac4a962bdb7e1957e3f01dcee51f089e` (9/9 RDNA3 suites PASS). Adds the upstream
`--sparse-meta q4` fix (`1b74907e`) and PR #20's prefill WMMA fragment-grid rebalance (+6.2–8.5% prefill at 7.8K–259K
with `--ubatch 1024`; [round](../results/20261201-huihui-gsqrco-tintero-nib/README.md)). **Prebuilt download**: GitHub
release [`nib-1b74907-pr20-rocm10-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/nib-1b74907-pr20-rocm10-gfx1100),
`nib-1b74907-pr20-thinkcap-rocm10-gfx1100-linux-x64.tar.gz`, sha256
`1a8974e62465741bc62306564aa00f49e6155270d48f79e2d3ba752d04916033` (no ROCm runtime bundled; on CachyOS use Arch's
generic `libamdhip64.so.7` via `local.toml` `[build] hip_runtime_lib`). Rollback: `80d96d0`.

**Engine in use 2026-11-30 to 2026-12-01 (rollback): `80d96d0`** (= v0.4.1 code, the five RDNA3 prefill commits) plus the thinking-cap
patch ([`engine-patches/nib-reasoning-budget-80d96d0.patch`](../engine-patches/nib-reasoning-budget-80d96d0.patch)),
in `~/IA/Motores/src/nib-80d96d0`, same build command as the `9c32475` build
([archive](archive/engines-builds-2026.md#nib-build-sources-2e16cf0-and-9c32475-2026-11-25-to-2026-11-30)); the profile passes `--ubatch 1024`
([round](../results/20261129-inkling-engines/README.md#unbound-v31-gsq-rco-abiray-on-nib-80d96d0-2026-11-30)).

Not llama.cpp: [Chromadera/nib](https://github.com/Chromadera/nib), a C++17/HIP engine written only for
Inkling-2-Mini on gfx1100 (DSpark drafter, Quest sparse attention, vision, multi-slot). Commit
`2e16cf0b824a3d22eceecc2a4502cb922e285b7f` (2026-11-24), Apache-2.0. Reads only GGUF Q8_0 + NVFP4
(the Nib-Pack layout). `local.toml` `engines.nib` = the checkout; `launch.py` runs `build/nib serve`
with `mtp.safetensors` from the GGUF's folder. With `[build] hip_runtime_lib` set, `launch.py`
starts it as `env LD_LIBRARY_PATH=<its folder>:/opt/rocm/lib`, i.e. on Arch's runtime instead of CachyOS's
([install](sop/install.md#known-errors)). Build command and request surface of the `2e16cf0` and
`9c32475` builds (2026-11-25 to 2026-11-30) are in
[`archive/engines-builds-2026.md`](archive/engines-builds-2026.md#nib-build-sources-2e16cf0-and-9c32475-2026-11-25-to-2026-11-30).

## Superseded, deleted and retired builds (moved 2026-12-08)

The table above keeps the engines in use and their live rollbacks. The inventory rows, recipes and
long blocks of every other build and engine — Qwen4 report-only challengers (`maya-qwen4moe`,
`strata-q4-lite`), the b13029 Qwen4 build, the b12633 candidate, the older `hip-kvmix` builds
(b11846 and older), the deleted/discarded builds, `maya-ik2` and `llama-inkling-rdna3` — are in
[`archive/engines-builds-2026.md`](archive/engines-builds-2026.md). Any of them rebuilds with
`scripts/build_engine.py --ref <tag>` plus the patches in `engine-patches/`.

### `llama-b11160-linux-rocm10-gfx1100-kvmix` (previous `hip-kvmix` engine)

Moved to [`archive/engines-builds-2026.md`](archive/engines-builds-2026.md#llama-b11160-linux-rocm10-gfx1100-kvmix-previous-hip-kvmix-engine).

### `llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix` (`hip-kvmix` engine 2026-10-06 to 2026-10-18, rollback)

Moved to [`archive/engines-builds-2026.md`](archive/engines-builds-2026.md#llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-2026-10-06-to-2026-10-18-rollback).

### `llama-b11371-linux-rocm10-gfx1100-kvmix` (`hip-kvmix` engine adopted 2026-10-03, superseded)

Moved to [`archive/engines-builds-2026.md`](archive/engines-builds-2026.md#llama-b11371-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-adopted-2026-10-03-superseded).

### `maya-inkling-mini-hip` (`maya-ik2`, experimental, Inkling-2-Mini only)

Retired on 2026-12-08, when the Inkling aliases dropped to `inkling2-mini-huihui-nib` and the `262k-maya`
/ `315k-maya` profiles went with it. Build recipe, launcher wiring, run config and lessons are in
[`archive/engines-builds-2026.md`](archive/engines-builds-2026.md#maya-inkling-mini-hip-maya-ik2-experimental-inkling-2-mini-only).
Its published release [`maya-ik2-f472e94-rocm10-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/maya-ik2-f472e94-rocm10-gfx1100) stays downloadable.

### `llama-inkling-rdna3-cb0e46960-linux-rocm10-gfx1100-kvmix` (experimental, Inkling-2-Mini only)

Retired on 2026-12-08 with the other Inkling aliases; the only engine measured with Inkling-2-Mini at 262K
(42.0 tok/s, 22,423 MiB). Fork scope, checks and lesson are in
[`archive/engines-builds-2026.md`](archive/engines-builds-2026.md#llama-inkling-rdna3-cb0e46960-linux-rocm10-gfx1100-kvmix-experimental-inkling-2-mini-only).

## Other engines evaluated (2026-09-26)

Moved to [`archive/engines-builds-2026.md`](archive/engines-builds-2026.md#other-engines-evaluated-2026-09-26):
ROCm 10.0.0 runtime, BeeLlama v0.4.7, exllamav3-rocm and the pinned-clock Vulkan re-test. All were
rejected or parked; the measurements behind each verdict are in `docs/measurements/engines.md`.

## KVMem trial (prepared 2026-09-30, not run)

Moved to [`ENGINES-EXPERIMENTS.md`](ENGINES-EXPERIMENTS.md#kvmem-trial-round-1-run-2026-09-30-not-adopted).

## Upstream watchlist (2026-09-29)

Moved to [`ENGINES-EXPERIMENTS.md`](ENGINES-EXPERIMENTS.md#upstream-watchlist-2026-09-29).

## Not included here

Windows binaries (`*-bin-win-*`) and any NVIDIA/CUDA engine folder are not inventoried or
measured here. Windows is documented best-effort, not measured
([`hardware/windows.md`](hardware/windows.md), [`sop/install.md`](sop/install.md)); CUDA is out of scope.

## Source

Research behind these build flags (upstream `docs/build.md`, the `GPU_TARGETS` vs. `AMDGPU_TARGETS`
naming, why `GGML_HIP_ROCWMMA_FATTN` no longer exists, K/V FlashAttention kernel support per
backend) is in `docs/measurements/engines.md` and `docs/SOURCES.md`.
