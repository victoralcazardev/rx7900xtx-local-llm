# Tried and not adopted

Everything measured on this card (RX 7900 XTX, RDNA3, gfx1100) that lost or was set aside.
Reasoning and dates: [`DECISIONS.md`](DECISIONS.md); current state: [`STATUS.md`](STATUS.md).

## Flags and server settings

| Item | Key numbers | Evidence |
|---|---|---|
| `-ub 1024` / `2048` (27B) | No gain at depth. 1024: +590 MiB VRAM. 2048: +1.8 GiB, pp -1.7%, code tg -3.6% (128K). `-ub 256` adopted at 262K. | [speculative.md](measurements/speculative.md#-ub-and-mtp-screening-at-128k-fill-272-w-2026-09-25), [memory.md](measurements/memory.md) |
| `-ub` 512 / 2048 / 4096 on Qwen4 (contended run) | Ran under VAAPI video job (66–123 tok/s); superseded by clean rerun adopting `-b 4096 -ub 4096`. | [flags](../results/20261206-qwen4-flags/README.md), [clean](../results/20261206-qwen4-flags-clean/README.md) |
| Qwen4 `--no-warmup` / `-lm mmap` (Avalon) | Load time 56.2 / 57.4 s vs. 56.4–63.6 s default (no ≥30 s gain). Default kept. | [clean](../results/20261206-qwen4-flags-clean/README.md) |
| Qwen4 MTP `n=3` / `n=4` & n-gram stacking (Avalon) | `n=3/4` lose 10–24% vs. `n=2`. `map-k4v` / `ngram-simple` hit 259–260 tok/s (+96%) on 260K copy, but -5.4..-5.7% raw median on 260K novel code. | [clean](../results/20261206-qwen4-flags-clean/README.md) |
| `--spec-draft-n-max 4` (and 5) | 240K: 21.4 tok/s (66% accept) vs. n=3 23.3 (71%, -8%); native TILE engine: -9.5..-22.7%. | [speculative.md](measurements/speculative.md#n4-checked-again-at-240k-exact-adopted-flags--ub-256-2026-09-26), [results](../results/20261023-mtp-n4-240k-pr30792q51/README.md) |
| `--spec-draft-p-min` 0.3 / 0.6 / 0.75 / 0.8 | 0.3 (128K): noise. 0.8 (190K): speed flat. 0.60/0.75 (empty): 68.9 -> 66.2/59.8 tok/s. | [speculative.md](measurements/speculative.md) |
| `-ctkd q8_0 -ctvd q8_0` (draft KV) | Draft KV -480 MiB, compute buffer +1,036 MiB: net +426 MiB VRAM. Kept f16. | [memory.md](measurements/memory.md) |
| `-np` > 1 (extra slots) | Prefill starves other slots. Wall time vs. 1 slot queued: 2+MTP +8.6%, 2 no-MTP +6.0%, 4 +25.6%. | [concurrency.md](measurements/concurrency.md#1-vs-2-vs-4-slots-mtp-onoff-2026-09-25) |
| `--ctx-checkpoints` 32 / 4 | 32 rejected (RAM); 4 superseded by **10** (post-compaction prefill 48,030 -> 20,025 tok, 70 -> 33 s, 11.5 GiB RssAnon). | [replay](../results/20261106-ctx-checkpoints-replay/README.md), [memory.md](measurements/memory.md#prompt-cache-reuse-and-context-checkpoints-2026-09-29) |
| Vision (`mmproj`) on 27B at 200K+ | VRAM/context cost not worth it; off at 262K. | [DECISIONS.md](DECISIONS.md) |
| Power: 303 W stock | 272 W costs pp -6% (487 -> 459 at 190K) for hotspot 99°C vs. 100–106°C (>104°C ceiling). 272 W adopted. | [thermals-power.md](measurements/thermals-power.md) |

## Backend, toolchain and engines

| Item | Key numbers | Evidence |
|---|---|---|
| Vulkan (b11160) | 11–23 vs. ROCm 39 tok/s (mclk drops to 456–772 MHz). Pinned mclk: HIP still +63% (0K), +18% (64K). | [engines.md](measurements/engines.md) |
| ROCm 7.2.4 compiler | tg 33.9 vs. 36.8–36.9 tok/s (-7.5% at 16K). ROCm 10 compiler adopted. | [engines.md](measurements/engines.md) |
| ROCm 10.0.0 runtime (TheRock) | -1..-2% tg, ~-5% pp, higher variance vs. system 7.2.4 runtime. | [results](../results/20260926-rocm-runtime-ab/) |
| BeeLlama v0.4.7 + KVarN | KLD ~0.0020–0.0022 (2.7x q8/q8); 128K tg64 10.53 vs. 16.64 (-37%), pp 92.5 vs. 383.3. | [kv-quality.md](measurements/kv-quality.md#beellama-kvarn-kld-2026-09-26), [screen](../results/20261003-kvarn-beellama-screen/README.md) |
| `kvmix-vec4` patch | +20% ms/step vs. plain `kvmix`. | [speculative.md](measurements/speculative.md) |
| `stew675/llama-cpp-rdna-boosts` | Only -2.5% ms/step; GQA-6 band needs K=V type (cannot run `q8_0`/`q5_1`), plain -12%. | [ENGINES.md](ENGINES.md), [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md#status-after-the-2026-10-03-test-session-annotations-to-this-review) |
| PR #29827 port (chunked FA convert) | 240K: -0.39 GiB VRAM, code -2.9%, non-deterministic. | [results](../results/20261006-pr29827-port-b11454/README.md) |
| Lemonade / `nasone32` / prebuilt HIP | None ships native K `q8_0` + V `q5_1` TILE FA (+18–27% at 240K). | [ENGINES.md](ENGINES.md), [ENGINES-EXPERIMENTS.md](ENGINES-EXPERIMENTS.md#engine-alternatives-review-2026-11-22-desk-review-nothing-built) |
| exllamav3-rocm (+ TabbyAPI) | Stale since 2026-09-26; Q8 KV caps ~192–196K (<262K). | [ENGINES.md](ENGINES.md), [SOURCES.md](SOURCES.md) |
| vLLM (ROCm), HyperQwen, Paiton, ROCmFPX, glm53 | Not run: CUDA-only, RDNA4/3.5-only, 55+ GiB RAM, or no 262K 4-bit KV on 24 GB. | [SOURCES.md](SOURCES.md#vllm-on-rocm-and-hyperqwen-2026-10-03), [SOURCES.md](SOURCES.md#vllm-rocm-forks-and-low-bit-llamacpp-forks-2026-10-03) |
| `GGML_CUDA_GRAPH_OPT=1` / `-DGGML_LTO=ON` | Graph opt: -1.5% (0K), -3.6..-3.9% (240K). LTO: within ±0.6%, `libggml-hip.so` identical. | [graph](../results/20261003-graph-opt-mtp/README.md), [lto](../results/20261006-t12-lto-b11454/README.md) |
| KVMem (`kvmem-llama.cpp`) | Budget 28,672 block 32: 45.5 vs. 20.8 tok/s at 244K (2.2x), 8/8 retrieval; 49,152 crashes. Agent run pending. | [kvmem.md](measurements/kvmem.md) |
| Strata IQ2_XS arms (v0.2.8) | 120K stalls without `GPU_PINNED_MIN_XFER_SIZE`; hipBLASLt -16–25% tg; `--prefill 16384` pp 331 vs. 552–672. | [results](../results/20261030-strata-iq2xs-baseline/README.md) |
| llama.cpp v0.9.0 vs. b11846 | 64K: copy -4.6%, essay/code -7.0/-4.9%, pp -2.2%; adopted by operator choice. | [results](../results/20261105-huihui-iq3s-262k/README.md) |
| Nib `bdc9307` | Start-up SIGSEGV in `hipGraphInstantiate` (5/19 starts vs. 0/15 on `2e16cf0`). | [results](../results/20261125-nib-bdc9307/README.md) |
| Nib PR #18 above 262K | 320K works (108–117 tok/s), but 524K `q4_1` faulted ("Page not present") and hard-reset GPU. | [round](../results/20261129-inkling-engines/README.md#above-262k-on-nib-pr-18-q7-and-the-gpu-reset) |
| Nib `--sparse-meta q4` (`1b74907`+PR #20) | Saves 0.03 GiB VRAM (22.09 vs. 22.12), drops 259K prefill -5.5% (3,205 vs. 3,391). | [round](../results/20261201-huihui-gsqrco-tintero-nib/README.md) |
| Tintero `dc52e6f` + DFlash2 | Nib wins dense (143–66.5 vs. 91–46.3), sparse (106.9 vs. 90.5 at 258K), pp 1.08–2.05x. | [results](../results/20261127-tintero-dflash2/README.md) |
| Tintero PR #60 (`v0.3.0`, DFlash2 + RDNA3) | 141.7 tok/s at 7.8K, loses to Nib at 33K–259K (60–111 vs. 116), pp 2.6–2.9x slower (1,103–1,218 vs. 3,192–3,391). | [round](../results/20261201-huihui-gsqrco-tintero-nib/README.md) |
| Abiray Unbound v3.1 GSQ-RCO IQ3_S (as published) | 16.28 GiB VRAM, but 259K decode 66.8 vs. NVFP4 graft 112.4 (-39%/step); graft adopted instead. | [round](../results/20261129-inkling-engines/README.md#unbound-v31-gsq-rco-abiray-on-nib-80d96d0-2026-11-30) |
| Qwen4 engines without a gfx1100 path (desk review) | Basalt (Blackwell sm_120 only), Tintero Qwen4 (CUDA only), alesha-pro/Strata (CUDA sm_86), Nib and maya (Inkling only). Not run. | [models/qwen4.md](models/qwen4.md#engines-for-qwen4-on-gfx1100-desk-review-2026-12-06) |
| llama.cpp b13029 for Qwen4-35B-A3B (IQ3_S, q8_0 KV, MTP n=2, 262K) | Avalon `fb78456b1` decodes 116–109 vs. 79–35 tok/s at 7.8K–259K, pp 2,186 vs. 924 at 259K, 2.8 vs. 0.6 GiB free. | [results](../results/20261206-qwen4-engine-screen/README.md) |

## Models, quantization and speculative alternatives

| Item | Key numbers | Evidence |
|---|---|---|
| 27B weight quants | PPL: IQ3_XXS 6.948, **IQ3_S-mtp 6.734** (62.2 tok/s, 62% accept), HauhauCS IQ4_XS 6.823, RVN Q4_K_M-mtp 6.710 (48.2). | [kv-quality.md](measurements/kv-quality.md#weight-quantization-matrix-perplexity-toks) |
| KV `q4_0/q4_0` & `q8_0/q8_0` | `q4/q4`: KLD 0.002450 (4x `q8/q8`), <98% top-1. `q8/q8` vs. `q8/q5_1`: +591 MiB, no faster on TILE, ≤240K only. | [kv-quality.md](measurements/kv-quality.md#kv-cache-quantization-kld-vs-f16), [E2](../results/20261024-kv-q8q8-240k-pr30792q51/README.md) |
| Qwen4 KV `q8_0/q4_0` (SC117, Avalon `fb78456b1`, 262K) | Saves 640 MiB of KV (2,834 vs. 3,474 MiB); no decode gain (117.7/95.3 vs. 116.6/106.2 tok/s at 33K/259K, one 83.9 rep), pp +7-10% inside the ~6% session noise, needles 16/16 both; published Qwen4 k8v4 KLD +0.0043. `q8_0/q8_0` kept. | [stage 3](../results/20261206-qwen4-kv/README.md) |
| Strata 0.2.23 + ISTA Inkling IQ3_S | Decode 57.8/44.3/25.0/17.6 tok/s, pp 1,764–846 (1/2–1/6 Nib) on a file that fits VRAM. | [results](../results/20261127-strata-0223-inkling-iq3s/README.md) |
| Inkling DSpark on fork / `maya-ik2` | Fork: vocab mismatch (PR #32218). `maya-ik2`: loads with `.kpack` but -4..-17% decode at every depth. | [fork](../results/20261122-inkling-dspark-fork/README.md), [round](../results/20261123-inkling-round/README.md#dspark-drafter-the-hiperrorinvalidimage-cause-fixed-slower-on-this-card) |
| Inkling Unbound v1.0 (bartowski IQ4_NL) | Needs re-type (17.29 GB); slower (103.5 vs. 106.1), unstable 128K pp (622–1,771), GSM8K 185/192. | [round](../results/20261123-inkling-round/README.md#candidate-bartowski-nokeepai_inkling-2-mini-unbound-iq4_nl-not-adopted) |
| `IK2_SUFFIX` / `IK2_KV=fp4-global` / `fp8-global` | `SUFFIX`: copy ~9x, novel -8..-13% (opt-in only). `fp4-global`: -16%/-34% tg at 32K/128K. `fp8-global`: pp -12%, no tg gain. | [round](../results/20261123-inkling-round/README.md) |
| archmag3 self-distilled DSpark on nib | 1.69–2.06 vs. 1.77–2.16 tok/step, decode 110–123 vs. 111–137 tok/s. | [round](../results/20261129-inkling-engines/README.md#self-distilled-dspark-drafter-archmag3-queue-q6c-2026-11-29-2348-0000) |
| DFlash2 / DSpine / `ngram-mod` / prob MTP | DFlash2 n=7 at 240K: essay -36%, copy -53%. DSpine: ~64–98K cap. `ngram-mod`: pool bias. Prob MTP: wall -2.1..-3.3%. | [speculative.md](measurements/speculative.md), [E4](../results/20261024-e4-mtp-prob-240k/README.md) |
| Inkling AD-Q4_K (AtomicChat) | Fits 262K only on fork (41–42 tok/s); upstream b12633 falls back to CPU-MoE (4.5 tok/s). | [results](../results/20261122-inkling-uncensored-ad-q4k/README.md) |
| Unsloth UD-IQ2_XS on Strata v0.2.11 | 2.6–8.2 tok/s (squeeze 10.8); 39.4 GiB experts spill to SSD (24–51 GB/req). | [results](../results/20261105-strata-unsloth-ud-iq2xs/README.md) |
