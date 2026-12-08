# Engine build archive (2026): superseded, deleted and retired builds

Build recipes, patches, inventory rows and hashes moved out of [`docs/ENGINES.md`](../ENGINES.md): the
`hip-kvmix` builds deleted locally on 2026-10-30 or discarded (moved 2026-11-23), and the superseded
build rows, Qwen4 report-only challengers and retired Inkling engines (`maya-ik2`,
`llama-inkling-rdna3`) (moved 2026-12-08), so that file keeps the engines in use and their live
rollbacks. Rebuild any of these with `scripts/build_engine.py --ref <tag>` plus the listed patches.
Text is verbatim from each move except relative links re-based for this folder. The engines currently
in use are in [`docs/ENGINES.md`](../ENGINES.md): Avalon `bd30fae5f` for Qwen4 and the llama.cpp
v0.9.0 `hip-kvmix` build for the 27B alias; every other llama.cpp build, and every non-llama.cpp
engine, is described here.

### `llama-b11718-linux-rocm10-gfx1100-kvmix` (previous `hip-kvmix` engine, 2026-10-18 to 2026-10-23)

llama.cpp b11718 (commit `547208dca`, `LLAMA_VERSION` 0.7), no patch: PR #29509 was closed
unmerged on 2026-10-15 and its fix landed upstream as
[#30514](https://github.com/ggml-org/llama.cpp/pull/30514) (kv-cache: honor PARTIAL_ONLY in the
plain KV cache). Same recipe and toolchain as the b11160 build below (ROCm 10.0.0 TheRock venv,
`gfx1100`, same `GGML_CUDA_FA_QUANTS`); runtime: system ROCm 7.2.4. `--version`:
`0.7.0-dev (build 1, commit 547208d)` (shallow clone). `--help` vs. b11454: new `--moe-cache-mib`
and `--spec-draft-n-ubatch`; `--port` default 8080 -> 9931 (the launcher always passes `--port`);
no default changed for the `models.toml` flags. SHA256: `libggml-hip.so`
`5c264baa7dd53ae821ba883d605688ac96de353dd381c8579f110ff9cc039cae`, `libllama-server-impl.so`
`0c21f1486ccdfd97b63678eb45087501a575c0aecc318a63300a78b3dc0a7eac`. **Measured only at 240K** (A/B
vs. b11454 + PR #29509, 2026-10-18, run after the switch): no kernel slowdown; PPL parity, other
depths and retrieval were not re-run, so the headline numbers in `STATUS.md` are still b11454's. No
release asset. Rollback:
`llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix`.

### `llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix` (`hip-kvmix` engine 2026-10-06 to 2026-10-18, rollback)

llama.cpp b11454 (commit `462524043`, `LLAMA_VERSION` 0.6) plus
[PR #29509](https://github.com/ggml-org/llama.cpp/pull/29509) head
`b3c27359975ea4fb0f400785de3fc2729a35708a` (server: do not store the draft KV in context
checkpoints; still open upstream, the diff applies cleanly). Same recipe and toolchain as the
b11160 build below (ROCm 10.0.0 TheRock venv, `gfx1100`, same `GGML_CUDA_FA_QUANTS`); runtime:
system ROCm 7.2.4. `--version`: `0.6.0-dev (build 154, commit 462524043)`. `--help` is identical
to b11371: no default changed for the `models.toml` flags. SHA256: `libggml-hip.so`
`7d1c9debd3899244ff803a0bd039c49e9df21112f98d9a00d5c9d59f6f6555c6`, `libllama-server-impl.so`
`1cf9a51f5cf92a302f306e74752bbc456a54228e43e2262fd1a9f5a5e7d8d575` (the launcher hash equals
b11371's). At 240K on the adopted profile: tg +0.7..+3.2%, prefill and VRAM within noise, same
wikitext-2 PPL
([`results/20261006-b11454-engine-update/`](../../results/20261006-b11454-engine-update/README.md)).
**Prebuilt download**: GitHub release [`engine-b11454-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11454-rocm10-gfx1100-kvmix),
`llama-b11454-pr29509-rocm10-gfx1100-kvmix-linux-x64.tar.gz`, sha256 `60dafa459f7534069c3e15fc85f4bc6fd29537558603f61b86f7ecfaa3adbb46` (same layout as the b11371 asset plus
`pr29509-b3c2735.diff`; ROCm runtime not bundled). Rollback: `llama-b11371-pr29509-linux-rocm10-gfx1100-kvmix` (b11371 + the same
patch, local trial engine since 2026-10-04, see
[`ENGINES-EXPERIMENTS.md`](../ENGINES-EXPERIMENTS.md#llamacpp-pr-29509-local-trial-2026-10-04)).

### `llama-b11371-linux-rocm10-gfx1100-kvmix` (`hip-kvmix` engine adopted 2026-10-03, superseded)

llama.cpp b11371 (commit `99b9548`), built with the exact recipe of the b11160 build below (cmake
options unchanged; `GGML_CUDA_FA_QUANTS` is still honored). `--version`: `0.5.0-dev (build 71,
commit 99b9548)` (the build number comes from the local clone). Runtime: system ROCm 7.2.4, like the
b11160 build. `--help` vs. b11160 adds only `--rpc` and `--spec-draft-sampling` (default `greedy`);
no default changed for the `models.toml` flags. Speed, VRAM and generated tokens equal b11160
([`results/20261003-b11371-mtp-draft-sampling/`](../../results/20261003-b11371-mtp-draft-sampling/README.md));
adopted as the newer base, not for speed. **Prebuilt download**: GitHub release
[`engine-b11371-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11371-rocm10-gfx1100-kvmix),
`llama-b11371-rocm10-gfx1100-kvmix-linux-x64.tar.gz`, sha256
`159d2be7538f0932ae41c787a2e14bf849a796b6597eb0d0e1416393b92a137b` (same layout as the b11160 asset;
ROCm runtime not bundled). The local-ai-registry recipe still pins the b11160 asset below.

### `llama-b11160-linux-rocm10-gfx1100-kvmix` (previous `hip-kvmix` engine)

**Prebuilt download**: the exact build (the files above plus `BUILD.txt` and llama.cpp's MIT
`LICENSE`, ROCm runtime not bundled) is published as the GitHub release
[`engine-b11160-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11160-rocm10-gfx1100-kvmix):
`llama-b11160-rocm10-gfx1100-kvmix-linux-x64.tar.gz`, sha256
`f1cb8e2683c94cc5891a11af7876058d50e2c0556f0ffeb92d2451bf659fc3ec`. It is the artifact the
[local-ai-registry](https://github.com/0xSero/local-ai-registry) host launch for this profile pins.

llama.cpp b11160 (commit `70c4e1582`), built locally with the **same toolchain and flags as the
official `ubuntu-rocm-10.0` CI binary** (`release.yml`, job `ubuntu-24-rocm`): ROCm 10.0.0 installed
as Python "TheRock" wheels in an isolated venv (does not touch the system):

```bash
uv venv --python 3.12 ~/src/rocm10-venv && source ~/src/rocm10-venv/bin/activate
uv pip install --index-url https://stable.repo.amd.com/rocm/whl-next/ "rocm[libraries,devel]==10.0.0"
export ROCM_PATH=$(rocm-sdk path --root) HIP_PATH=$ROCM_PATH \
       CMAKE_PREFIX_PATH=$(rocm-sdk path --cmake) PATH=$(rocm-sdk path --bin):$PATH

cmake -B build-rocm10 -S . -DCMAKE_HIP_COMPILER="$(hipconfig -l)/clang" -DCMAKE_BUILD_TYPE=Release \
  -DGGML_BACKEND_DL=ON -DGGML_NATIVE=OFF -DCMAKE_INSTALL_RPATH='$ORIGIN' \
  -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON -DGGML_CPU_ALL_VARIANTS=ON -DGPU_TARGETS=gfx1100 \
  -DGGML_HIP=ON -DHIP_PLATFORM=amd \
  -DGGML_CUDA_FA_QUANTS="f16-f16;bf16-bf16;q8_0-q8_0;q8_0-q5_1;q8_0-q4_1;q4_0-q4_0"
cmake --build build-rocm10 -j 14 --target llama-server llama-bench llama-perplexity
```

Differences from the official binary: `gfx1100` only (not a multi-architecture fat binary), and
FlashAttention kernels compiled for the K `q8_0` + V `q5_1`/`q4_1` mix, which the official binary
doesn't ship. At runtime it uses the system's ROCm 7.2.4 libraries by default
(`/opt/rocm/lib`) — the ROCm 10 venv above is a **build-time** toolchain only.

**Compiled vs. runtime ROCm, explicit**: `hip-kvmix` is compiled with ROCm 10.0.0 (the venv above)
but at runtime resolves `libamdhip64.so.7`, `librocblas.so.5`, `libhipblas.so.3` and
`libhsa-runtime64.so.1` to the system's ROCm 7.2.4 install (`/opt/rocm/lib`, distro packages
`rocm-core`/`hip-runtime-amd`/`rocblas`/`hipblas`, all 7.2.4). Community advice to "use ROCm 7.x"
already applies to this runtime; what's untested is the *compiler* codegen (ROCm 7.2.4 vs. 10 —
see `llama-b11160-linux-rocm-gfx1100-kvmix` above, ~9% slower) and the ROCm 10 *runtime* libraries
(fails to load today, see `docs/measurements/engines.md`).

### `llama-b11160-linux-rocm10-gfx1100-kvmix-vec4` (discarded)

Same as `kvmix` above, plus a 1-line patch to `ggml/src/ggml-cuda/fattn.cu` (the AMD branch, no
MMA/MFMA): with quantized KV, the VEC kernel is used for up to 4 tokens per batch instead of 2. MTP
n=2/3 verifies 3-4 tokens per step; without the patch that routes through the TILE kernel, which
converts the KV cache to f16 on every layer, every step. Only `libggml-hip.so` differs from
`kvmix`. **Measured and discarded**: +20% ms/step at ~190K depth vs. plain `kvmix` — see
`docs/measurements/speculative.md`.

### `llama-b11160-linux-rocm-gfx1100-kvmix` (discarded)

llama.cpp b11160 (commit `70c4e1582`), built with the system's ROCm 7.2.4 (Arch packages
`hip-runtime-amd`, `rocblas`, `hipblas`; `rocm-llvm` clang 22) instead of the ROCm 10 venv toolchain:

```bash
PATH=/opt/rocm/bin:$PATH ROCM_PATH=/opt/rocm HIP_PATH=/opt/rocm HIPCXX=/opt/rocm/lib/llvm/bin/clang \
cmake -S . -B build-gfx1100 -DGGML_HIP=ON -DGPU_TARGETS=gfx1100 -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_HIP_FLAGS="--rocm-path=/opt/rocm" -DCMAKE_PREFIX_PATH=/opt/rocm \
  -DGGML_CUDA_FA_QUANTS="f16-f16;bf16-bf16;q8_0-q8_0;q8_0-q5_1;q8_0-q4_1;q4_0-q4_0"
cmake --build build-gfx1100 -j 14 --target llama-server llama-bench llama-perplexity
```

Same FA-kernel difference from the official binary as `kvmix` above, but built entirely against the
older ROCm 7.2.4 toolchain (not just the runtime). **Measured and discarded**: about 9% slower than
the `kvmix` build that uses the ROCm 10 toolchain — see `docs/measurements/engines.md`.

### `llama-rdnaboosts-v16-ebbb18522-rocm10-gfx1100` (experimental)

Fork `stew675/llama-cpp-rdna-boosts`, release `v16-ebbb18522-r13` (16 patches, `git am` on top of
llama.cpp `ebbb18522`; tree `bb7b6d07` matches the release's own `release.json`). Built with the
same ROCm 10 venv and flags as `kvmix` above, but with
`-DGGML_CUDA_FA_QUANTS="f16-f16;bf16-bf16;q8_0-q8_0;q8_0-q5_1"` (no `q8_0-q4_1`). Key runtime
environment variable: `GGML_CUDA_FA_KV_NATIVE` — unset means auto (native `q8_0` in FlashAttention,
no F16 copy); `=0` means the old F16 path. Verified with
`test-backend-ops -o FLASH_ATTN_EXT -p 'hsk=256.*q8_0'`: 10/10 passed. **Measured and not adopted**:
only -2.5% ms/step at ~190K depth vs. `kvmix` — not worth maintaining a separate fork for that gain.
See `docs/measurements/speculative.md`.

## Superseded build rows moved 2026-12-08

These rows were the rest of the [`docs/ENGINES.md`](../ENGINES.md) inventory: superseded builds, dead
candidates and retired engines. Their recipes follow below, and the surviving builds keep a 1-line
row with their published release in the live file.

| Engine folder | Status | Commit / build | SHA256 (`llama-server`) |
|---|---|---|---|
| `maya-qwen4moe-v1.2.6-linux-rocm-gfx1100` / `v1.2.8` (not a llama.cpp build) | Report-only challenger, not adopted (tested 2026-12-08 at 262K; `v1.2.6` trails Avalon and scores 15/16 needles; `v1.2.8` with `MAYA_Q4_GPU_SCALE=on` still trails by -54.4% pp / -27.8% tg at 33K, [shootout](../../results/20261208-qwen4-3engine-shootout/README.md), [screen](../../results/20261208-qwen4-round2-screen/README.md)) | [mw00/project-maya](https://github.com/mw00/project-maya) `v1.2.6` (`ed98d3cb`) & `v1.2.8` (`78a56599`), ROCm 10.2.0 (`7.17.26434`), `LicenseRef-Maya-Attribution-1.0` (`v1.2.7` is Windows+NVIDIA only) | `cf508faa...` (`v1.2.6`), `a8b1f192...` (`v1.2.8`) |
| `strata-q4-lite-0.1.76-hip-rx7900` (not a llama.cpp build) | Report-only challenger, not adopted; retired with Strata on 2026-12-08 (tested 2026-12-08 at 262K; trails Avalon on decode/prefill with 17.4 GiB RSS and GPU pauses, [shootout](../../results/20261208-qwen4-3engine-shootout/README.md)) | [Niko1221/Strata](https://github.com/Niko1221/Strata) `v0.2.28` prebuilt (`0.1.76`, `aa611eaf7274`), MIT, portable bundled ROCm 10.2 (`v0.2.29` / `0.1.77` is CUDA-only) | `353fc527...` (`strata`; tarball `ea4cbcc9...`) |
| `llama-b13029-linux-rocm-gfx1100-kvmix` | Built 2026-12-06 for Qwen4, loses the engine screen (decode -32% to -68%) | b13029 / `abc7f6f2d`, own build with `scripts/build_engine.py`, no patch (mainline `GGML_CUDA_FA_QUANTS` replaces `pr30792-q5_1`), FLASH_ATTN_EXT 11/11 | `7794ba8d889be9afaac72ffcbdc8464602d7f7f3b809305a5c4bd407b05f4532` |
| `llama-b12633-pr30792q51-linux-rocm10-gfx1100-kvmix` | Candidate, not adopted ([recipe below](#llama-b12633-pr30792q51-linux-rocm10-gfx1100-kvmix-candidate-2026-11-22-not-adopted)) | b12633 / `9c10c94e1` + local `pr30792-q5_1.patch` rebased | `fefb558933a11198a35e4a4ec592b243a3d96df0dd56914c1e938b08ace7ae77` (launcher; `libllama-server-impl.so` `9edc270e068cee19d2f28a28b2aa5a54d5da60166fa7ac4afd73b010a7c697dc`) |
| `llama-b11846-pr30792q51-linux-rocm10-gfx1100-kvmix` | Previous `hip-kvmix` (2026-10-24 to 2026-11-05; [recipe below](#llama-b11846-pr30792q51-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-2026-10-24-to-2026-11-05-rollback)) | b11846 / `1a24df1` + local `pr30792-q5_1.patch` kernel hunks | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `6ae92a82ad656b4d02ce9ef621a8034d384f496846bc9134cbefecbbebbf3878`) |
| `llama-b11820-pr30792q51-linux-rocm10-gfx1100-kvmix` | Previous `hip-kvmix` (2026-10-23 to 2026-10-24; [recipe below](#llama-b11820-pr30792q51-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-2026-10-23-to-2026-10-24-rollback-and-llama-b11820-linux-rocm10-gfx1100-kvmix)) | b11820 / `d77256999f21` + local `pr30792-q5_1.patch` | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `ea6b95ef53e991f3ee49faff2f9b3590ad856500f547c7fc806b005c46301caf`) |
| `llama-b11820-linux-rocm10-gfx1100-kvmix` | Control arm of the 2026-10-23 A/B (neutral vs. b11718); not used; deleted locally 2026-10-30 | b11820 / `d77256999f21`, own build | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher) |
| `llama-b11718-linux-rocm10-gfx1100-kvmix` | Previous `hip-kvmix` (2026-10-18 to 2026-10-23); deleted locally 2026-10-30 ([recipe below](#llama-b11718-linux-rocm10-gfx1100-kvmix-previous-hip-kvmix-engine-2026-10-18-to-2026-10-23)) | b11718 / `547208dca`, own build (b11160 recipe, no patch) | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `0c21f1486ccdfd97b63678eb45087501a575c0aecc318a63300a78b3dc0a7eac`) |
| `llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix` | Previous `hip-kvmix` (2026-10-06 to 2026-10-18); deleted locally 2026-10-30 ([recipe below](#llama-b11454-pr29509-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-2026-10-06-to-2026-10-18-rollback)) | b11454 / `462524043` + PR #29509 | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `1cf9a51f5cf92a302f306e74752bbc456a54228e43e2262fd1a9f5a5e7d8d575`) |
| `llama-b11371-pr29509-linux-rocm10-gfx1100-kvmix` | Local trial engine 2026-10-04 to 2026-10-06, deleted locally 2026-10-30 ([trial](../ENGINES-EXPERIMENTS.md#llamacpp-pr-29509-local-trial-2026-10-04)) | b11371 / `99b9548` + PR #29509, own build | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `f494e4021a8814bc77cacb2333ba44b40a1ce34a63c2eb0c229d20ae7a153ae7`) |
| `llama-b11371-linux-rocm10-gfx1100-kvmix` | Superseded `hip-kvmix` (adopted 2026-10-03; replaced by the PR #29509 trial build on 2026-10-04; its release stays downloadable; it lacks PR #29509, so the measured rollback is the local b11371 + PR #29509 build above; [recipe below](#llama-b11371-linux-rocm10-gfx1100-kvmix-hip-kvmix-engine-adopted-2026-10-03-superseded)) | b11371 / `99b9548`, own build | `410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6` (launcher; `libllama-server-impl.so` `98ee4acd09bb15ff97994790148c0593fb7a63ac617dec3d517b9d2a73a38557`) |
| `llama-b11160-linux-rocm10-gfx1100-kvmix` | Older `hip-kvmix` (adopted until 2026-10-03; release still downloadable, pinned by the local-ai-registry recipe; [recipe below](#llama-b11160-linux-rocm10-gfx1100-kvmix-previous-hip-kvmix-engine)) | b11160 / `70c4e1582`, own build | `3d8565952bcd74cd4e0d3be3a56221619c25da6176d3716972b75b1cc0a34128` |
| `llama-b11160-linux-rocm10-gfx1100-kvmix-vec4` | Discarded, [recipe below](#llama-b11160-linux-rocm10-gfx1100-kvmix-vec4-discarded) (+20% ms/step at depth vs. `kvmix`, see `docs/measurements/speculative.md`) | b11160 / `70c4e1582` + 1-line patch | `3d8565952bcd74cd4e0d3be3a56221619c25da6176d3716972b75b1cc0a34128` (same front-end; patch is in `libggml-hip.so`) |
| `llama-b11160-linux-rocm-gfx1100-kvmix` | Discarded, [recipe below](#llama-b11160-linux-rocm-gfx1100-kvmix-discarded) (~9% slower than the ROCm-10-toolchain build, see `docs/measurements/engines.md`) | b11160 / `70c4e1582`, own build, older ROCm 7.2.4 system toolchain | `7c27f7fd7c0398075b2837a531c98cc6c57766ff107d671c1c7b06c18d6cd1b2` |
| `llama-rdnaboosts-v16-ebbb18522-rocm10-gfx1100` | Experimental, not adopted, [recipe below](#llama-rdnaboosts-v16-ebbb18522-rocm10-gfx1100-experimental) (only -2.5% ms/step at depth; not worth maintaining a fork, see `docs/measurements/speculative.md`) | `stew675/llama-cpp-rdna-boosts` v16-`ebbb18522`-r13, 16 patches on llama.cpp `ebbb18522` | `3d8565952bcd74cd4e0d3be3a56221619c25da6176d3716972b75b1cc0a34128` (same front-end) |
| `maya-inkling-mini-hip` (`build-ik2/maya-ik2`, not a llama.cpp build) | Retired 2026-12-08 with the Inkling aliases; [recipe below](#maya-inkling-mini-hip-maya-ik2-experimental-inkling-2-mini-only) | `GodGMN/maya-inkling-mini` branch `hip-port` `f472e94` + local cherry-pick `549d734` | `a064a1e059191d8ff8cafd9d9cc0354a3fa784fc55529d69d1b946d7649e92f0` (`maya-ik2` `f472e94`); rollback `e142adbb4d7fdee7b9ee7037498936e986bf8beecf62dee461b871d5808b0a92` (`2b31ffeaa`) |
| `llama-inkling-rdna3-cb0e46960-linux-rocm10-gfx1100-kvmix` | Retired 2026-12-08 with the Inkling aliases; the only engine measured at 262K with Inkling-2-Mini; [recipe below](#llama-inkling-rdna3-cb0e46960-linux-rocm10-gfx1100-kvmix-experimental-inkling-2-mini-only) | `GodGMN/llama.cpp` branch `inkling-rdna3` `cb0e46960` (tag `b12600` + 6 commits), built as published (no local patch) | `fefb558933a11198a35e4a4ec592b243a3d96df0dd56914c1e938b08ace7ae77` (same front end as b12633; `libggml-hip.so` `0734ce9771709d07b75473095cccd93c0b8e549766d0819ebc8aa2dc94367096`) |

### `llama-b11846-pr30792q51-linux-rocm10-gfx1100-kvmix` (`hip-kvmix` engine 2026-10-24 to 2026-11-05, rollback)

llama.cpp b11846 (commit `1a24df1`, `--version` `0.7.0-dev (build 200)`), same recipe as b11820 below
(`build.sh`: ROCm 10.0.0 venv, `GPU_TARGETS=gfx1100`, same `GGML_CUDA_FA_QUANTS`). Source, from a clean
checkout of tag b11846: `patch -p1 --fuzz=3 < tests-kvmix-cases.patch` (two hunks, offsets 5 and 17), then
`git apply --exclude=tests/test-backend-ops.cpp pr30792-q5_1.patch` (its test hunk conflicts with the
Qwen-shape cases). `--help` identical to b11820. FlashAttention Qwen-shape cases
(`-p 'hsk=256.*type_K=q8_0'`) 30/30 OK, 12 of them `q8_0`/`q5_1`. At 240K within +0.5% of b11820
with the same patch and identical greedy text; coding suite 6/6
([results](../../results/20261024-engine-b11846-240k/README.md)). SHA256: `libggml-hip.so`
`0be4c1a3fbf945965262e20d810b4c70dacf3370f8ecf35b44c988401679776b`.
**Prebuilt download**: GitHub release [`engine-b11846-rocm10-gfx1100-kvmix`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/engine-b11846-rocm10-gfx1100-kvmix),
`llama-b11846-pr30792q51-rocm10-gfx1100-kvmix-linux-x64.tar.gz`, sha256
`4811e9ff7b02cbfa21e8993f964c5e71c1f0fab6fe4b5631f2e5a6223cc83c76` (adds `pr30792-q5_1.patch`,
`tests-kvmix-cases.patch` and `BUILD.txt`; ROCm runtime not bundled).

### `llama-b11820-pr30792q51-linux-rocm10-gfx1100-kvmix` (`hip-kvmix` engine 2026-10-23 to 2026-10-24, rollback) and `llama-b11820-linux-rocm10-gfx1100-kvmix`

llama.cpp b11820 (commit `d77256999f21`, `--version` `0.7.0-dev`), the b11718 recipe
([above](#llama-b11718-linux-rocm10-gfx1100-kvmix-previous-hip-kvmix-engine-2026-10-18-to-2026-10-23)) unchanged
(ROCm 10.0.0 venv, `GPU_TARGETS=gfx1100`, same `GGML_CUDA_FA_QUANTS`). `--help` vs. b11718 adds only
`--connect` / `--connect-code`; no default of a `models.toml` flag changed. The `pr30792q51` build adds
[`pr30792-q5_1.patch`](../../results/20261022-fa-native-q8q51-tile-op-level/pr30792-q5_1.patch) (open PR
#30792 + a `q5_1` V TILE loader, native dequant only for `ne[1] <= 8`). At 240K on the production
profile it decodes 18-27% faster than plain b11820 with identical greedy text, the same VRAM and prefill,
and passes the coding suite 6/6 ([results](../../results/20261023-d1-pr30792q51-240k/README.md); op level:
[results](../../results/20261022-fa-native-q8q51-tile-op-level/README.md)). Rebuild from source: the patch
applies to b11820; a newer base needs a rebase until PR #30792 merges with `q5_1` V covered.

|File|b11820|b11820 + pr30792q51|
|---|---|---|
|`llama-server`|`410a809bcd04ffaa46100dd68b29eb5d6d0fb12b84d25bc3c543ce18c7968ac6`|same|
|`libggml-hip.so`|`53a485ffb56317f69184ed7b8f05afc4664c25f00e647e94573bfb8d9f495650`|`96da7109b361e0b7547eafe3ae478b08140a727d47d9b5655b150d99af822389`|

`libllama-server-impl.so` differs between any two builds (the web UI is downloaded at configure time).

### `llama-b12633-pr30792q51-linux-rocm10-gfx1100-kvmix` (candidate, 2026-11-22, not adopted)

llama.cpp tag `b12633` (`9c10c94e16ebc4f3ed7c06264a93bf7e019c3f26`, `--version` `1.0.0-dev (build 12633)`),
523 commits after v0.9.0 and the first release past the v1.0.0 tag. Same recipe and patches as the
v0.9.0 build; the v1.0.0 FA symbol rename did not break the patch, and exactly one hunk (`flash_attn_tile`,
mask base pointer now includes the per-head offset) was rebased by hand. Build 6 min 21 s.
`--help`: 336 → 343 long options, nothing `models.toml` uses changed its default; added
`--moe-cache-cpu-share`, `--ple`/`--shard`, media/tool privacy flags; removed `-dt, --defrag-thold`;
`--spec-type` gains `draft-dflash2` and `draft-lilicorr`. FA Qwen-shape cases 30/30 on four runs, then
intermittent `SIGSEGV` inside the system ROCm runtime (pre-existing: pristine b12633 and v0.9.0 die the
same way, `MUL_MAT_ID` 1077/1077 passes) — the [backend-op tests](../../results/20261122-engine-b12633/README.md#backend-op-tests)
section says what to rerun before trusting it. Inkling-2-Mini at 262K does not fit this build (12,765 MiB of
compute buffer).
**Not adopted**: no 240K A/B and no coding suite (deferred to Qwen4); the engine in use stays v0.9.0.

### Qwen4-35B-A3B report-only challengers (2026-12-08, not adopted)

Measured head-to-head against Avalon on the identical patched `SC117 IQ3_XXS` model at
262K ([shootout](../../results/20261208-qwen4-3engine-shootout/README.md),
[screen](../../results/20261208-qwen4-round2-screen/README.md)); none cleared the promotion margin:

- **`maya-qwen4moe-v1.2.6-linux-rocm-gfx1100` & `v1.2.8`**: [mw00/project-maya](https://github.com/mw00/project-maya)
  `v1.2.6` (`ed98d3cb`, sha256 `cf508faa...`) and `v1.2.8` (`78a56599`, sha256 `a8b1f192...`), built
  with ROCm 10.2.0 (`7.17.26434`), licensed under `LicenseRef-Maya-Attribution-1.0`. Report-only, not
  adopted (`v1.2.7` is a Windows+NVIDIA compile fix; `v1.2.8` `MAYA_Q4_GPU_SCALE=on` adds +25.4% 33K
  prefill on 96 CUs but still trails Avalon `bd30fae5f` by -54.4% pp / -27.8% tg, early-stopped).
- **`strata-q4-lite-0.1.76-hip-rx7900`**: [Niko1221/Strata](https://github.com/Niko1221/Strata)
  `v0.2.28` prebuilt (`0.1.76`, `aa611eaf7274`), tarball sha256 `ea4cbcc9...`, `strata` sha256
  `353fc527...`, MIT license, portable bundled ROCm 10.2 (`hipblaslt 100200`). Report-only, not
  adopted (`v0.2.29` / `0.1.77` ships CUDA-only assets; `hip-rx7900` stays `0.1.76`); Strata itself
  was retired on 2026-12-08 ([`strata-2026.md`](strata-2026.md)).

### `maya-inkling-mini-hip` (`maya-ik2`, experimental, Inkling-2-Mini only)

Retired 2026-12-08, when the Inkling aliases dropped to `inkling2-mini-huihui-nib` and the `262k-maya` and
`315k-maya` profiles went with them.

Not llama.cpp: Project Maya's Inkling-only engine (`alesha-pro/maya-inkling-mini`, CUDA) as ported to gfx1100 by
`GodGMN/maya-inkling-mini` branch `hip-port`, commit `2b31ffeaa802414a14032a4fdf43b93cf871a20d` (2026-11-22). Built in
`~/IA/Motores/src/maya-inkling-mini-hip` with our ROCm 10 TheRock venv instead of the author's ROCm 7.2.1 container
(41 s, no errors):

```bash
git clone --branch hip-port https://github.com/GodGMN/maya-inkling-mini.git maya-inkling-mini-hip
curl -fLsS https://codeload.github.com/ggml-org/llama.cpp/tar.gz/3cf03257f219afbe7334045ff7c6a06ac68c627d | tar xz
source build-env.sh            # ROCm 10 TheRock venv, as for the llama.cpp builds
cmake -S maya-inkling-mini-hip -B maya-inkling-mini-hip/build-ik2 -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DSTRATA_ENABLE_HIP=ON -DSTRATA_PREFILL_MMQ=ON -DSTRATA_BUILD_TESTS=ON \
  -DCMAKE_HIP_COMPILER=$ROCM_PATH/llvm/bin/clang++ -DCMAKE_PREFIX_PATH="$CMAKE_PREFIX_PATH;$ROCM_PATH" \
  -DCMAKE_HIP_ARCHITECTURES=gfx1100 -DGPU_TARGETS=gfx1100 \
  -DSTRATA_GGML_DIR=$PWD/llama.cpp-3cf03257f219afbe7334045ff7c6a06ac68c627d
cmake --build maya-inkling-mini-hip/build-ik2 -j14 --target maya-ik2 ik2_kernels_test ik2_host_ref_test
```

- **Runtime**: `maya-ik2` links the venv's `libamdhip64`/`hipBLAS`/`rocBLAS` through its RUNPATH, not the system's
  CachyOS 10.1 build ([install](../sop/install.md#known-errors)). **Gotcha**: the venv's rocBLAS has no gfx1100 Tensile
  files, so the engine dies on the first GEMM (`Cannot read .../rocblas/library/TensileLibrary.dat ... for GPU arch :
  gfx1100`, exit -14); `ROCBLAS_TENSILE_LIBPATH=/opt/rocm/lib/rocblas/library` (system rocBLAS 10.1, 150 gfx1100
  files) fixes it.
- **rocBLAS has no GPU code of its own here**: the venv's `librocblas.so.5` ships its kernels in a separate per-arch
  package (`.hip_fatbin` empty, `.rocm_kpack_ref` -> `../.kpack/blas_lib_gfx1100.kpack`, wheel `rocm-sdk-device-gfx1100`),
  so any non-Tensile rocBLAS call (the DSpark drafter's `Sgemv`) fails with `hipErrorInvalidImage`. `LD_LIBRARY_PATH`
  cannot swap it (`libhipblas` uses `DT_RPATH`); `LD_PRELOAD` of a copy with the `.kpack` beside it works
  ([round 3](../../results/20261123-inkling-round/README.md#dspark-drafter-the-hiperrorinvalidimage-cause-fixed-slower-on-this-card)). Plain decode does not need it.
- **2026-11-23 update to `f472e94`**: `git worktree add --detach ../maya-inkling-mini-hip-f472e94 f472e94`, the
  production checkout's local diff applied, `ik2/` tokenizer and `ik2-abiray-paged.json` copied, `.venv` symlinked,
  then the same `cmake` lines with that source and build dir (45 s); `local.toml` `engines.maya` points at the worktree.
  Same speed, GSM8K and VRAM; the server's loop guard now handles reasoning segments ([round 3](../../results/20261123-inkling-round/README.md#round-3-2026-11-23-evening-hip-port-f472e94-dspark-loads-ik2_kvfp4-global)).
- **Published release** (2026-11-23): GitHub release tag `maya-ik2-f472e94-rocm10-gfx1100`, asset
  `maya-ik2-f472e94-rocm10-gfx1100-linux-x64.tar.gz` (the `maya-ik2` binary, our local `serve/` patch, LICENSE and
  BUILD.txt; no ROCm runtime, no model; decode 104.5 / 90.0 tok/s at 512 / 32K vs. 105.9 / 89.9 for the production
  build), sha256
  `2d23cd5151ce8c39c89ee7446643157e63ad4feef9d26325a70a009efe2c9401`. Same day as adoption, per [`sop/update-engine.md`](../sop/update-engine.md#publish-a-release).
  The packaged `maya-ik2` was rebuilt without a RUNPATH
  (`7ca635e47ca07d88ff5dafcf54e3b5789b4ea644ce40a799be67a35cb99a50c2`), so its notes carry the
  release's `LD_LIBRARY_PATH` line.
- **Python side**: `serve/` and `tools/` need `numpy jinja2 regex pyyaml tqdm requests pillow psutil
  "jsonschema>=4.18,<5"` (a `.venv` in the checkout); the tokenizer is exported from the GGUF with
  `tools/strata_tokenizer.py --gguf <gguf> --out ik2 --chat-template tools/ik2/chat_template.jinja --check`
  (vocab 200,058, 16/16 round trips).
- **Checks**: `ik2_kernels_test` all passed (31 s, including the 393K attention cases); `ik2_host_ref_test` needs
  a fixture from the author's oracle environment and was not run.
- **Python 3.14**: `tests/ik2_retrieval.py` fails at argparse setup (`badly formed help string`: a bare `%` in the
  `--inventory` help); escape it as `%%` locally before running the retrieval check.
- **Tuned run config** (2026-11-22, [run](../../results/20261122-inkling-maya-vs-fork/README.md)): the radeon preset
  plus `IK2_PAGED_KV=1` and `--chunk 2048` (decode +29% and prefill +13% at 262K); `IK2_FLASH_WAVES` 2 or 8 and
  `--chunk 1024` measured no better.
- **Server defaults**: a request without `temperature` decodes greedily unless the run config has a `sampling`
  block; `launch.py` writes the model's `[sampling]` there (vendor `temperature 1.0`, `min_p 0.0`).
- **Launcher wiring**: `local.toml` `engines.maya` points at the checkout (with `build-ik2/` and `.venv/`).
  `launch.py` writes `_tmp/maya/<alias>.maya.json` from the port's own preset
  (`docs/inkling2-mini/ik2-mini-gfx1100.json`, so preset updates arrive with `git pull`) plus the profile's
  `context`, `kv` (-> `IK2_KV`), `chunk` and `env`, then runs `.venv/bin/python serve/server.py --engine maya`
  on `[defaults].port`: an OpenAI and Anthropic API, so the `local-262k` harness provider works unchanged. The
  preset's `reasoning_effort` is dropped (vendor default, as on llama-server). Stop it with Ctrl+C in the
  foreground, or `python3 scripts/launch.py --stop` (SIGINT to `serve/server.py --engine maya`) after `--background`: the engine takes up to
  ~50 s to exit (the server then stops it); `pgrep -x maya-ik2` empty means the VRAM is free, and is what
  `launch.py` checks before starting. Verified 2026-11-22: launch, a Gentle-Shell-shaped streaming tool call
  (`model: local-262k`, `bash {"command":"ls -la"}`), stop, and `smoke.py` (96.5 tok/s, no engine left behind).
- **Updating**: `git -C <checkout> fetch origin && git -C <checkout> log --oneline HEAD..origin/hip-port`, read
  the new commits, then `git pull`, re-apply the local edits if they conflict (`git stash` first: the
  `549d734` tool-call fix and the `%%` retrieval fix), rebuild with the `cmake --build` line above, run
  `ik2_kernels_test`, and re-run `python3 scripts/smoke.py inkling2-mini-unc-q8d --profile 262k-maya`. Before
  keeping a speed change, repeat `tools/ik2_bench.py` on the same tokens
  ([run](../../results/20261122-inkling-maya-vs-fork/README.md)) and the paired GSM8K. Compare with alesha-pro's
  CUDA `main` (`git fetch alesha`) for fixes the port has not picked up yet.
- Reads only IQ4_NL, NVFP4 or Q8_0 experts ([why](../models/inkling-2-mini.md#engine-and-variant-review-2026-11-22-second-pass)).

**Lesson**: an Inkling-only CUDA port needs its own `STRATA_*` build variables, `ROCBLAS_TENSILE_LIBPATH` for the
venv's rocBLAS, and a `.kpack` workaround for any non-Tensile rocBLAS call; nib replaced it for Inkling on this card.

### `llama-inkling-rdna3-cb0e46960-linux-rocm10-gfx1100-kvmix` (experimental, Inkling-2-Mini only)

Retired 2026-12-08 with the other Inkling aliases.

`GodGMN/llama.cpp` branch `inkling-rdna3` at `cb0e469607c19b63b3d06a8b654fcebdd76fb889` (2026-11-21): tag
`b12600` plus an upstream #32704 backport and 5 commits adding an in-kernel relative-bias attention path
(`GGML_OP_INK_REL_BIAS`, `INK_FA_REL_BIAS`) and fused Inkling HIP kernels (`clip`, `situ`, `conv`, `mix`).
Built as published and **without** the local `q5_1` patch (8 min 01 s). Checks: 9/9
`INK_REL_BIAS`, 859/859 `FLASH_ATTN_EXT hsk=128`, 63/63 of the fork's own op cases, `test-ink-rel-bias`
`PASSED` (196,608 cells identical to the unfused chain). Scope, from the branch's own docs: every model on
every card can hit the q8_1 input cache (`GGML_CUDA_NO_Q8_CACHE=1` disables it) and the fusion matchers
(`GGML_INK_NO_FUSE=1`); the mmvq table change is RDNA3-only. It is the only engine measured at 262K with
Inkling-2-Mini (42.0 tok/s, 22,423 MiB) and it is not a candidate for the Qwen setup. Details and the
author's own speed claims: [`results/20261122-inkling-rdna3-fork/BUILD.md`](../../results/20261122-inkling-rdna3-fork/BUILD.md).

**Lesson**: the fork's own docs warn that any model can hit its q8_1 input cache and its fusion matchers, so it
is Inkling-only in practice, not a general base.

### Other engines evaluated (2026-09-26)

Community claims reviewed 2026-09-26 (`docs/SOURCES.md`) surfaced four candidates:

- **ROCm 10.0.0 runtime libraries** (TheRock, vs. the system ROCm 7.2.4 runtime, ROCm 10 compiler
  held constant) — **tested, rejected**: 1-2% slower tg, ~5% slower pp, higher variance. See
  `docs/measurements/engines.md`.
- **BeeLlama v0.4.7** (ROCm 7.2 prebuilt, `beellama-v0.4.7-bin-ubuntu-rocm-7.2-x64.tar.gz`, KVarN
  KV cache) — **tested, rejected**: KVarN's KLD is ~2.7x q8/q8's at every bit width; the binary
  itself is ~18-22% slower than `hip-kvmix`. See `docs/measurements/kv-quality.md`.
- **exllamav3-rocm** (+ patched TabbyAPI) — HIP port of ExLlamaV3, highest-risk candidate.
  **Deprioritized** after a read-only audit (fork of turboderp exllamav3 @6b84a21b, MIT, no
  CI, no security red flags; README numbers use synthetic prompts and random-token prefill, not
  comparable to ours) — lowest priority of the candidates, 15.3 GB EXL3 model leaves less VRAM
  headroom. See `docs/SOURCES.md`.
- **Vulkan re-test with the GPU memory clock pinned** — done 2026-09-29: pinning nearly doubles
  Vulkan decode at 64K depth but HIP still wins tg +63% at depth 0 and +18% at 64K, so Vulkan
  stays reference-only (see `docs/measurements/engines.md`). A latest-master Vulkan build is worth
  trying only if upstream shows a large Vulkan decode change.

### nib build sources `2e16cf0` and `9c32475` (2026-11-25 to 2026-11-30)

Neither is in use: production nib is `1b74907e` + PR #20, and the thinking cap lives on as
[`engine-patches/nib-reasoning-budget-80d96d0.patch`](../../engine-patches/nib-reasoning-budget-80d96d0.patch).

**Engine in use 2026-11-29 to 2026-11-30 (rollback): `main` `9c32475`** (PR #16 gfx1100 decode-deadlock fix, PR #13 VGPR spills) plus the
thinking-cap patch ([`engine-patches/nib-reasoning-budget-80d96d0.patch`](../../engine-patches/nib-reasoning-budget-80d96d0.patch), same hunks),
in `~/IA/Motores/src/nib-9c32475`: `cmake -B build -DCMAKE_BUILD_TYPE=Release -DROCM_PATH=/opt/rocm -DGPU_TARGET=gfx1100 &&
cmake --build build -j 6` (79 s), `build/nib` sha256 `603af6e4c330…`, `nib 0.4.0 (... git 9c32475)`. Same decode, prefill
+2-7% at 33K-259K, GSM8K 186/192, +0.64 GiB VRAM (21.81 vs. 21.17 GiB per its Config line); it must run on Arch's HIP runtime
(5/10 starts SIGSEGV on CachyOS's, 10/10 up on Arch's): [round](../../results/20261129-inkling-engines/README.md#start-reliability-and-quality-of-nib-main-at-262k-2026-11-29-evening).
Rollback: `engines.nib` = the `2e16cf0` + patch checkout (`~/IA/Motores/src/nib-thinkcap`).

Not llama.cpp: [Chromadera/nib](https://github.com/Chromadera/nib), a C++17/HIP engine written only for
Inkling-2-Mini on gfx1100 (DSpark drafter, Quest sparse attention, vision, multi-slot). Commit
`2e16cf0b824a3d22eceecc2a4502cb922e285b7f` (2026-11-24), Apache-2.0. Built in `~/IA/Motores/src/nib` with the system
ROCm (`/opt/rocm`): `cmake -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j 12` (38 s, 0 warnings).
Reads only GGUF Q8_0 + NVFP4 (the Nib-Pack layout). `local.toml` `engines.nib` = the checkout; `launch.py` runs
`build/nib serve` with `mtp.safetensors` from the GGUF's folder. With `[build] hip_runtime_lib` set, `launch.py`
starts it as `env LD_LIBRARY_PATH=<its folder>:/opt/rocm/lib`, i.e. on Arch's runtime instead of CachyOS's
([install](../sop/install.md#known-errors)). Known defects at this commit: `nib bench` hangs or segfaults,
`nib serve` without `--mtp` dies at warm-up ([Chromadera/nib#1](https://github.com/Chromadera/nib/issues/1)).
Trial and numbers: [`results/20261124-nib-trial/`](../../results/20261124-nib-trial/README.md).

Upstream `bdc9307` (2026-11-25, with `aa394af`) was measured and **not adopted**: with the base vendor's sampling
(`temp 1.0, top_p 1.0, top_k 0`) its exact GPU sampler decodes at 113-157 tok/s (was ~31) with text-identical greedy
output and GSM8K 187/192, but it segfaults in `hipGraphInstantiate` (drafter or decode graph capture) with ROCm
`7.16.0-4f6d503`: 3 of 9 `serve` starts in the A/B run and 2 of 10 in the retest, against 0/15 for `2e16cf0`
([results](../../results/20261125-nib-bdc9307/README.md); reported in
[nib#1](https://github.com/Chromadera/nib/issues/1#issuecomment-7163284160)). Re-test when upstream answers.

Request surface at `2e16cf0` (source-read 2026-11-25, `src/server.cpp` ~3075-3088 and 966-982): a chat request reads
`max_tokens` (or `max_completion_tokens`; **default 131072** when the client sends none, clamped to the slot
context), `temperature`, `top_p`, `min_p`, `top_k`, `seed`, `mtp`, `stream`, `stop`, and the thinking level from
`reasoning_effort` at the request top level first, then `chat_template_kwargs.reasoning_effort`, then
`enable_thinking: false` (in `chat_template_kwargs` or at the top level). `presence_penalty`, `frequency_penalty`,
`repeat_penalty` and DRY are ignored without an error, and upstream has no thinking cap: the production build adds
`--reasoning-budget N` with [`engine-patches/nib-reasoning-budget-2e16cf0.patch`](../../engine-patches/nib-reasoning-budget-2e16cf0.patch)
(`git apply` on `2e16cf0`, then the `cmake` lines above; profile key `reasoning_budget`), which closes the thinking
block after N tokens and logs `think-cap` ([checks](../../results/20261125-nib-reasoning-budget/README.md)). A top-level `reasoning_effort` of `none` (or `0`) becomes
"Thinking effort level: 0", which the measurement harnesses send; per the vendor card the minimum does not fully
disable reasoning. A request without any effort gets "Thinking effort level: 0.7" (medium; `format_effort_str`,
`src/server.cpp` ~932, source-read 2026-11-25), not the template's 0.9. Serve flags for sampling are only
`--default-temp/-top-p/-min-p/-top-k`. A request with `"mtp": false` runs the drafter-free decode path, measured at 6.7-10.2 tok/s on a
short prompt and ~0.4 tok/s at 8K (2026-11-25, [`results/20261125-nib-agent-levers/`](../../results/20261125-nib-agent-levers/README.md)):
never send it to the production server.

