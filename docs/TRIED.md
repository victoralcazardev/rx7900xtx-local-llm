# Tried and not adopted

Rejected or deferred items measured on RX 7900 XTX (`gfx1100`).
Rationale and dates: [`DECISIONS.md`](DECISIONS.md); current setup: [`STATUS.md`](STATUS.md).

## Flags and server settings

| Item | Key numbers | Evidence |
|---|---|---|
| `-ub 1024`/`2048` (27B) | 1024: +590 MiB. 2048: +1.8 GiB, pp -1.7%, code -3.6% (128K); `-ub 256` adopted. | [speculative.md](measurements/speculative.md#-ub-and-mtp-screening-at-128k-fill-272-w-2026-09-25), [memory.md](measurements/memory.md) |
| Qwen4 `-ub` 512/2048/4096 (contended) | VAAPI contention (66–123 tok/s); superseded by clean `-b/-ub 4096`. | [flags](../results/20261206-qwen4-flags/README.md), [clean](../results/20261206-qwen4-flags-clean/README.md) |
| Qwen4 `-b/-ub 8192` & `-md Q8_0` (Avalon `2526ed9b4`) | `8192`: +7% pp, 2,036 MiB free (<2 GiB). `-md Q8_0`: -18.0% tg (`-ngld all`, 121.4 vs. 148.0), +359K `majflt`; cut to `latin.bin` (`26bffaeb4`, B7): -33.1% code 259K. | [results](../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md), [B7](../results/20261210-qwen4-avalon-main-b7/README.md) |
| `GGML_CUDA_GDN_C64`/`F16`/`O16=1` (Avalon `bd30fae5f`) | Adds code pp (+11.2%/+5.6%), regresses code tg -11.4%/-4.1% (137.0/119.4 vs. 168.3/127.6) & 259K prose tg (116.5 vs. 121.7). | [results](../results/20261208-avalon-rdna3-update/README.md) |
| Qwen4 `--no-warmup`/`-lm mmap`/`n=3,4`/n-gram | Load 56–57 vs. 56–64 s; `n=3/4`: -10..-24%; n-gram: +96% 260K copy, -5.4..-5.7% novel code. | [clean](../results/20261206-qwen4-flags-clean/README.md) |
| `--spec-draft-n-max` 4/5 | 240K: 21.4 (66% acc) vs. n=3 23.3 (71%, -8%); TILE: -9.5..-22.7%. | [speculative.md](measurements/speculative.md#n4-checked-again-at-240k-exact-adopted-flags--ub-256-2026-09-26), [results](../results/20261023-mtp-n4-240k-pr30792q51/README.md) |
| `--spec-draft-p-min` 0.3/0.6/0.75/0.8 | 0.3 (128K): noise; 0.8 (190K): flat; 0.60/0.75 (0K): 68.9->66.2/59.8 tok/s. | [speculative.md](measurements/speculative.md) |
| Draft KV `q8_0/q8_0` (`-ctkd`/`-ctvd`) | KV -480 MiB, compute +1,036 MiB (net +426 MiB); kept f16. | [memory.md](measurements/memory.md) |
| `-np > 1` (extra slots) | Prefill starves slots; wall vs. 1 queued: 2+MTP +8.6%, 2 no-MTP +6.0%, 4 +25.6%. | [concurrency.md](measurements/concurrency.md#1-vs-2-vs-4-slots-mtp-onoff-2026-09-25) |
| `--ctx-checkpoints` 32/4 | 32 rejected (RAM); 4 superseded by **10** (48K->20K tok, 70->33 s, 11.5 GiB). | [replay](../results/20261106-ctx-checkpoints-replay/README.md), [memory.md](measurements/memory.md#prompt-cache-reuse-and-context-checkpoints-2026-09-29) |
| 27B vision (`mmproj`) at 200K+ | VRAM/context cost; off at 262K. | [DECISIONS.md](DECISIONS.md) |
| 303 W stock power | 272 W: pp -6% (487->459), hotspot 99°C vs. 100–106°C (>104°C); 272 W adopted. | [thermals-power.md](measurements/thermals-power.md) |
| Qwen4 `amd-engine` 512K tiered (`KV_HOT=262144`) | Parks ≤190K (360K: 223K); +6.9 GiB GTT. | [results](../results/20261213-qwen4-amd-engine-512k-tiered/README.md) |

## Backend, toolchain and engines

| Item | Key numbers | Evidence |
|---|---|---|
| Vulkan (b11160) | 11–23 vs. ROCm 39 tok/s (mclk 456–772 MHz); pinned mclk: HIP +63% (0K), +18% (64K). | [engines.md](measurements/engines.md) |
| ROCm 7.2.4 compiler | tg 33.9 vs. 36.8–36.9 (-7.5% at 16K); ROCm 10 adopted. | [engines.md](measurements/engines.md) |
| ROCm 10.0.0 runtime (TheRock) | -1..-2% tg, ~-5% pp, higher variance vs. 7.2.4. | [results](../results/20260926-rocm-runtime-ab/) |
| BeeLlama v0.4.7 + KVarN | KLD ~0.0020–0.0022 (2.7x q8/q8); 128K tg64 10.53 vs. 16.64 (-37%), pp 92.5 vs. 383.3. | [kv-quality.md](measurements/kv-quality.md#beellama-kvarn-kld-2026-09-26), [screen](../results/20261003-kvarn-beellama-screen/README.md) |
| `kvmix-vec4` patch | +20% ms/step vs. plain `kvmix`. | [speculative.md](measurements/speculative.md) |
| `stew675/llama-cpp-rdna-boosts` | -2.5% ms/step; GQA-6 needs K=V (no `q8_0/q5_1`), plain -12%. | [ENGINES.md](ENGINES.md), [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md#status-after-the-2026-10-03-test-session-annotations-to-this-review) |
| PR #29827 port (chunked FA) | 240K: -0.39 GiB VRAM, code -2.9%, non-deterministic. | [results](../results/20261006-pr29827-port-b11454/README.md) |
| Lemonade/`nasone32`/prebuilt HIP | None ships K `q8_0`+V `q5_1` TILE FA (+18–27% at 240K). | [ENGINES.md](ENGINES.md), [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md#engine-alternatives-review-2026-11-22-desk-review-nothing-built) |
| exllamav3-rocm (+ TabbyAPI) | Stale since 2026-09-26; Q8 KV caps ~192–196K (<262K). | [ENGINES.md](ENGINES.md), [SOURCES.md](SOURCES.md) |
| vLLM/HyperQwen/Paiton/ROCmFPX/glm53 | Not run: CUDA/RDNA4/3.5-only, 55+ GiB RAM, or no 262K 4-bit KV. | [SOURCES.md](SOURCES.md#vllm-on-rocm-and-hyperqwen-2026-10-03), [SOURCES.md](SOURCES.md#vllm-rocm-forks-and-low-bit-llamacpp-forks-2026-10-03) |
| `GGML_CUDA_GRAPH_OPT=1` / `GGML_LTO` | Graph: -1.5% (0K), -3.6..-3.9% (240K); LTO: ±0.6%, identical `libggml-hip.so`. | [graph](../results/20261003-graph-opt-mtp/README.md), [lto](../results/20261006-t12-lto-b11454/README.md) |
| KVMem (`kvmem-llama.cpp`) | 28,672/b32: 45.5 vs. 20.8 at 244K (2.2x), 8/8 retrieval; 49,152 crashes; agent pending. | [kvmem.md](measurements/kvmem.md) |
| Strata v0.2.8 IQ2_XS arms | 120K stalls without `GPU_PINNED_MIN_XFER_SIZE`; hipBLASLt -16..25% tg; `--prefill 16384` pp 331 vs. 552–672. | [results](../results/20261030-strata-iq2xs-baseline/README.md) |
| llama.cpp v0.9.0 vs. b11846 | 64K: copy -4.6%, essay/code -7.0/-4.9%, pp -2.2%; adopted by operator choice. | [results](../results/20261105-huihui-iq3s-262k/README.md) |
| Nib `bdc9307` | Start-up SIGSEGV in `hipGraphInstantiate` (5/19 vs. 0/15 on `2e16cf0`). | [results](../results/20261125-nib-bdc9307/README.md) |
| Nib PR #18 >262K | 320K works (108–117); 524K `q4_1` page-faulted and hard-reset GPU. | [round](../results/20261129-inkling-engines/README.md#above-262k-on-nib-pr-18-q7-and-the-gpu-reset) |
| Nib `--sparse-meta q4` (`1b74907`+PR#20) | -0.03 GiB (22.09 vs. 22.12), 259K pp -5.5% (3,205 vs. 3,391). | [round](../results/20261201-huihui-gsqrco-tintero-nib/README.md) |
| Tintero `dc52e6f` + DFlash2 | Nib wins dense (143–66.5 vs. 91–46.3), sparse (106.9 vs. 90.5 at 258K), pp 1.08–2.05x. | [results](../results/20261127-tintero-dflash2/README.md) |
| Tintero PR#60 (`v0.3.0`, DFlash2+RDNA3) | 141.7 at 7.8K; trails Nib 33K–259K (60–111 vs. 116), pp 2.6–2.9x slower (1,103–1,218 vs. 3,192–3,391). | [round](../results/20261201-huihui-gsqrco-tintero-nib/README.md) |
| Abiray v3.1 GSQ-RCO IQ3_S (stock) | 16.28 GiB, 259K tg 66.8 vs. NVFP4 graft 112.4 (-39%/step); graft adopted. | [round](../results/20261129-inkling-engines/README.md#unbound-v31-gsq-rco-abiray-on-nib-80d96d0-2026-11-30) |
| Qwen4 non-gfx1100 engines (desk review) | Basalt (`sm_120`), Tintero Qwen4 (CUDA), alesha-pro/Strata (`sm_86`), Nib/`maya-ik2` (Inkling only). | [models/qwen4.md](models/qwen4.md#engines-for-qwen4-on-gfx1100-desk-review-2026-12-06) |
| Qwen4 uncensored `IQ3_S` & new engines (desk review, 2026-12-10) | ISTA: `IQ3_S` = `IQ3_XXS` within noise (98.4% vs. 100.2%); Maggus407 only UD-IQ4_XS; rdna3-qwen4-opt 99-111 tg at 256K; Radiance 105.4 at 8K. | [sources](SOURCES-upstream.md#qwen4-uncensored-quants-and-gfx1100-engines-2026-12-10) |
| llama.cpp b13029 (Qwen4 262K) | Avalon tg 116–109 vs. 79–35, 259K pp 2,186 vs. 924, 2.8 vs. 0.6 GiB free. | [results](../results/20261206-qwen4-engine-screen/README.md) |
| Project Maya `v1.2.6` (Qwen4 262K) | Prose 99.9/95.2 tg, pp 1,840–2,127 (-49..-56%), 15/16 needles, 1.75M `majflt`; `ext-q8`/`c4096` <1.5 GiB free. | [shootout](../results/20261208-qwen4-3engine-shootout/README.md) |
| Project Maya `v1.2.8` (`MAYA_Q4_GPU_SCALE=on`) | +25.4% 33K pp on 96 CUs (2,181 vs. 1,739), still -54.4% pp / -27.8% tg behind Avalon `bd30fae5f` (94.3 vs. 130.6). | [screen](../results/20261208-qwen4-round2-screen/README.md) |
| Strata `0.1.76` (Qwen4 262K) | Prose 102.6/88.3 tg, pp 1,608–2,096 (-49..-64%), 16/16 needles, 17.4 GiB RSS + 15–35 s pauses; early-stopped. | [shootout](../results/20261208-qwen4-3engine-shootout/README.md) |

## Models, quantization and speculative alternatives

| Item | Key numbers | Evidence |
|---|---|---|
| 27B weight quants | PPL: IQ3_XXS 6.948, **IQ3_S-mtp 6.734** (62.2, 62% acc), HauhauCS IQ4_XS 6.823, RVN Q4_K_M-mtp 6.710 (48.2). | [kv-quality.md](measurements/kv-quality.md#weight-quantization-matrix-perplexity-toks) |
| KV `q4_0/q4_0` & `q8_0/q8_0` (27B) | `q4/q4`: KLD 0.002450 (4x `q8/q8`), <98% top-1. `q8/q8` vs. `q8/q5_1`: +591 MiB, no faster on TILE, ≤240K. | [kv-quality.md](measurements/kv-quality.md#kv-cache-quantization-kld-vs-f16), [E2](../results/20261024-kv-q8q8-240k-pr30792q51/README.md) |
| Qwen4 KV `q8_0/q4_0` (Avalon 262K) | -640 MiB KV (2,834 vs. 3,474), no tg gain (117.7/95.3 vs. 116.6/106.2), k8v4 KLD +0.0043; kept `q8_0/q8_0`. | [stage 3](../results/20261206-qwen4-kv/README.md) |
| `Qwen4-35B-A3B-Avalon-IQ4K` (5.09 bpw, 36.44 GiB) | On 31.25 GiB RAM: `--cache-ram 4096` +11.2 GiB `zram0` / 941K `majflt` / 33 s restore; `--cache-ram 0` trails `SC117` (136K `majflt`, 76.5 tg dip, 1,526 MiB free). Viable on ≥64 GB RAM. | [trial](../results/20261208-qwen4-avalon-iq4k/README.md) |
| `DefaultDF`/`Qwara` 4-bit abliterated Qwen4 | 0/40 `moe-f16.cu` down-proj layers (`IQ4_XS`/`Q5_K`/`Q6_K`/`Q4_K`/`IQ3_S`); downloads skipped. | [screen](../results/20261208-qwen4-round2-screen/README.md) |
| Strata 0.2.23 + ISTA Inkling IQ3_S | tg 57.8/44.3/25.0/17.6, pp 1,764–846 (1/2–1/6 Nib) despite fitting VRAM. | [results](../results/20261127-strata-0223-inkling-iq3s/README.md) |
| Inkling DSpark on fork/`maya-ik2` | Fork: vocab mismatch (PR#32218). `maya-ik2`: loads via `.kpack`, -4..-17% tg all depths. | [fork](../results/20261122-inkling-dspark-fork/README.md), [round](../results/20261123-inkling-round/README.md#dspark-drafter-the-hiperrorinvalidimage-cause-fixed-slower-on-this-card) |
| Inkling Unbound v1.0 (bartowski IQ4_NL) | Needs re-type (17.29 GB); slower (103.5 vs. 106.1), 128K pp 622–1,771, GSM8K 185/192. | [round](../results/20261123-inkling-round/README.md#candidate-bartowski-nokeepai_inkling-2-mini-unbound-iq4_nl-not-adopted) |
| `IK2_SUFFIX` / `IK2_KV=fp4`/`fp8-global` | `SUFFIX`: copy ~9x, novel -8..-13% (opt-in). `fp4`: -16%/-34% tg (32K/128K). `fp8`: pp -12%, flat tg. | [round](../results/20261123-inkling-round/README.md) |
| archmag3 self-distilled DSpark (nib) | 1.69–2.06 vs. 1.77–2.16 tok/step; tg 110–123 vs. 111–137. | [round](../results/20261129-inkling-engines/README.md#self-distilled-dspark-drafter-archmag3-queue-q6c-2026-11-29-2348-0000) |
| DFlash2/DSpine/`ngram-mod`/prob MTP | DFlash2 n=7 240K: essay -36%, copy -53%. DSpine: ~64–98K cap. `ngram-mod`: pool bias. Prob MTP: wall -2.1..-3.3%. | [speculative.md](measurements/speculative.md), [E4](../results/20261024-e4-mtp-prob-240k/README.md) |
| Inkling AD-Q4_K (AtomicChat) | Fits 262K only on fork (41–42); b12633 falls back to CPU-MoE (4.5). | [results](../results/20261122-inkling-uncensored-ad-q4k/README.md) |
| Unsloth UD-IQ2_XS (Strata v0.2.11) | 2.6–8.2 tok/s (squeeze 10.8); 39.4 GiB experts spill to SSD (24–51 GB/req). | [results](../results/20261105-strata-unsloth-ud-iq2xs/README.md) |
