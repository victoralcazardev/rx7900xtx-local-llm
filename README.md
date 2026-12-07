# rx7900xtx-local-llm

**262K-context local LLMs on one AMD Radeon RX 7900 XTX (24 GB, gfx1100)**: validated configs, a launcher
and reproducible benchmark evidence for one card, one server. Not a multi-GPU, CUDA, or vLLM/Ollama guide.

[![License: MIT](https://img.shields.io/badge/code%20license-MIT-blue.svg)](LICENSE)
[![License: CC BY 4.0](https://img.shields.io/badge/docs%20license-CC%20BY%204.0-lightgrey.svg)](LICENSE)
[![CI](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml/badge.svg)](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml)

## Default setup (2026-12-06)

| Model | Quant | Engine | Context | Headline numbers |
|---|---|---|---|---|
| Qwen4-35B-A3B abliterated, SC117 | GSQ-RCO `IQ3_XXS` (15.54 GB) | [Avalon](https://github.com/freriadoc/Avalon) `fb78456b1` | 262,144, KV `q8_0`/`q8_0`, MTP `n=2`, `-b/-ub 4096`, `--cache-ram 6144` | **125.3 / 110.9 tok/s** decode prose (**134–138 / 119** code), **4,207 / 3,786 tok/s** prefill at 33K / 260K; GSM8K 48/48; needles 16/16; 0/8 refusals; **2.5–3.1 GiB VRAM free** |

```bash
python3 scripts/launch.py          # serves the default on http://127.0.0.1:8080, OpenAI-compatible
python3 scripts/launch.py --dry-run  # print the command instead of running it
```

Measured in four stages on this card (engine screen, quant gate, KV, clean flags):
[stage 1](results/20261206-qwen4-engine-screen/README.md) ·
[stage 2](results/20261206-qwen4-quant-gate/README.md) ·
[stage 3](results/20261206-qwen4-kv/README.md) ·
[stage 4](results/20261206-qwen4-flags-clean/README.md). Full flags and open questions:
[`docs/STATUS.md`](docs/STATUS.md), [`docs/models/qwen4.md`](docs/models/qwen4.md).

## Setups

| Setup | Alias | Role |
|---|---|---|
| Inkling-2-Mini abliterated (huihui-ai) on Nib | `inkling2-mini-huihui-nib` / `262k-nib` | rollback (the previous default): 98–114 tok/s, 16.6 GiB with vision, GSM8K 47/48 ([owner](docs/models/inkling-2-mini.md)) |
| Inkling-2-Mini Unbound v3.1 (NVFP4-Mixed) on Nib | `inkling2-mini-unbound-nib` / `262k-nib` | optional max speed: 116–121 tok/s, ~0.5–1.4 GiB free ([owner](docs/models/inkling-2-mini.md)) |
| Inkling-2-Mini uncensored (Abiray) on `maya-ik2` | `inkling2-mini-unc-q8d` / `262k-maya` | 106 / 90 / 69 / 54 tok/s at 512–262K, GSM8K 187/192 ([owner](docs/models/inkling-2-mini.md)) |
| Qwen3.8-27B abliterated (huihui-ai) on `hip-kvmix` | `huihui-iq3s-mtp` / `262k-q8q51-mtp` | previous model line, 22.12 GiB peak at 262K ([owner](docs/models/qwen38-27b.md)) |
| Qwen3.8-Flash-Next on Strata | — | parked: no set installed; experts spill to the SSD on a 32 GiB host ([owner](docs/models/strata-qwen-flash-next.md)) |

`python3 scripts/launch.py <alias> --profile <profile>`. One engine serves `:8080` at a time; the harness
side (one `local-262k` provider) is in [`docs/STATUS.md`](docs/STATUS.md).

## Key findings

- **ROCm/HIP, not Vulkan:** generation is 2-3.5x faster here ([engines.md](docs/measurements/engines.md)).
- **262K fits in 24 GB** with quantized KV: `q8_0`/`q8_0` on Qwen4 (KV 3,474 MiB, 3.5–4.4 GiB free), Q8_0 +
  Quest sparse on Nib, paged E4M3 on `maya-ik2`, K `q8_0` + V `q5_1` on llama.cpp
  ([kv-quality.md](docs/measurements/kv-quality.md)).
- **A vendor-port engine can double mainline:** on Qwen4-35B-A3B, Avalon decodes 116–109 tok/s where
  llama.cpp b13029 manages 79–35 at 7.8K–259K, with 2.8 vs. 0.6 GiB of VRAM left
  ([results](results/20261206-qwen4-engine-screen/README.md)).
- **272 W cap:** ~6% prefill cost, hotspot 7-8 °C cooler ([thermals-power.md](docs/measurements/thermals-power.md)).

## Quick start

Requires **Python 3.11+** (stdlib only) and the ROCm runtime.

1. **Engine and model.** The default needs an Avalon `gfx1100` build and the SC117 GGUF (file 1 of 2) with
   the ISTA n-gram table (file 2 of 2), every file on the NVMe:

```bash
python3 scripts/build_engine.py --repo https://github.com/freriadoc/Avalon --ref fb78456b1
```

   The two model files, their sha256 and the sampling are in [`docs/models/qwen4.md`](docs/models/qwen4.md);
   prebuilt releases and download steps for the other engines are in [`docs/ENGINES.md`](docs/ENGINES.md).
2. **Configure, check, launch:**

```bash
cp local.example.toml local.toml && $EDITOR local.toml   # models_root + engine paths
python3 scripts/check-sync.py          # validate models.toml + local.toml
python3 scripts/launch.py --dry-run    # print the command for the default
python3 scripts/launch.py              # serve on http://127.0.0.1:8080
```

Keep the 272 W cap ([power-cap.md](docs/sop/power-cap.md)) and avoid GPU-heavy apps while the model is
loaded; more in [launch-model.md](docs/sop/launch-model.md).

## Where things live

- `models.toml`, `local.example.toml` — single source of truth for models, profiles and machine paths.
- `scripts/`, `bench/`, `tests/`, `engine-patches/` — launcher, benchmarks, stdlib tests, local patches.
- [`docs/STATUS.md`](docs/STATUS.md) — setups in use, headline numbers, flags, open questions.
- [`docs/TRIED.md`](docs/TRIED.md), [`docs/DECISIONS.md`](docs/DECISIONS.md) — what lost; append-only
  decision log with reasons and rollback.
- [`docs/ENGINES.md`](docs/ENGINES.md), [`docs/models/`](docs/models/), [`docs/hardware/`](docs/hardware/gpu-7900xtx.md),
  [`docs/sop/`](docs/sop/), [`docs/STYLE.md`](docs/STYLE.md) — builds, models, GPU, runbooks, rules.
- [`docs/measurements/`](docs/measurements/), [`docs/SOURCES.md`](docs/SOURCES.md),
  [`results/INDEX.md`](results/INDEX.md) — curated findings, external claims, every run with its raw data.
- [`docs/sop/optimize-setup.md`](docs/sop/optimize-setup.md),
  [`docs/measurements/ceilings.md`](docs/measurements/ceilings.md) — hill-climb procedure (ceilings, lever
  order, A-B-A, six gates) and the measured 272 W hardware limits.

## Troubleshooting

- **Hang on resume or frozen desktop**: never suspend with a server loaded (`launch.py` uses
  `systemd-inhibit`); keep VRAM headroom ([coexistence.md](docs/measurements/coexistence.md)).
- **Generation far slower**: Vulkan or dual-backend binary, or CPU fallback ([engines.md](docs/measurements/engines.md),
  [llama.cpp #23199](https://github.com/ggml-org/llama.cpp/issues/23199)).
- **`400 exceed_context`**: provider and launched context disagree; run `python3 scripts/check-sync.py`.
- **Qwen4 answers HTTP 500** on a thinking-off request: send
  `chat_template_kwargs: {"enable_thinking": false}` with `reasoning_effort: off`.

## Tested setup

| Component | Spec |
|---|---|
| GPU | AMD Radeon RX 7900 XTX, 24 GB (RDNA3, gfx1100), 272 W cap |
| CPU / RAM | Ryzen 7 5700X (8C/16T), 32 GiB |
| OS / runtime | CachyOS (Arch-based), Arch `hip-runtime-amd` 10.1 for HIP engines |
| Engines | Avalon `fb78456b1` (default), Nib `1b74907`, `maya-ik2` `f472e94`, llama.cpp v0.9.0 + TILE patch ([`ENGINES.md`](docs/ENGINES.md)) |

Every layer runs on the GPU, so CPU and RAM barely matter ([`hardware/`](docs/hardware/gpu-7900xtx.md)).

## Credits

| Project / person | Link | What this repository takes |
|---|---|---|
| freriadoc | [Avalon](https://github.com/freriadoc/Avalon) | Qwen4-35B-A3B engine of the default setup |
| SC117 | [Qwen4 abliterated GSQ-RCO](https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF) | Abliterated `IQ3_XXS` of the default setup |
| Chromadera | [nib](https://github.com/Chromadera/nib) | Inkling-only HIP engine (`1b74907` + PR #20), Quest sparse, DSpark, vision |
| ggml-org llama.cpp | [llama.cpp](https://github.com/ggml-org/llama.cpp) | `hip*` builds; FA quant pairs; PR #30792 `q8_0` KV kernel (Woody-Hu) |
| Project Maya & alesha-pro | [project-maya](https://github.com/mw00/project-maya), [maya-inkling-mini](https://github.com/alesha-pro/maya-inkling-mini) | `maya-ik2` engine family and CUDA original |
| GodGMN | [`maya-ik2` port](https://github.com/GodGMN/tintero) | gfx1100 `maya-ik2` HIP port (`hip-port` `f472e94`) |
| Niko1221 | [Strata](https://github.com/Niko1221/Strata) | Flash-Next MoE engine |
| ISTA-DASLab | [Qwen4](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF), [Qwen3.8-27B](https://huggingface.co/ISTA-DASLab/Qwen3.8-27B-GSQ-RCO-GGUF), [Inkling](https://huggingface.co/ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF) | GSQ-RCO quants and the Qwen4 n-gram table |
| degenmeowster, nokeepai, Abiray | [Nib-Pack](https://huggingface.co/degenmeowster/Inkling-2-Mini-Nib-Pack), [Unbound](https://huggingface.co/nokeepai/Inkling-2-Mini-Unbound-GGUF), [Uncensored](https://huggingface.co/Abiray/Inkling-2-Mini-Uncensored-GGUF) | NVFP4 pack + `mmproj`, Unbound v3.1 edit, uncensored `IQ4_NL` |
| Thinking Machines, Qwen, huihui-ai | [Inkling-2-Mini](https://huggingface.co/thinkingmachines/Inkling-2-Mini), [Qwen4](https://huggingface.co/Qwen/Qwen4-35B-A3B), [huihui-ai](https://huggingface.co/huihui-ai) | Base models, DSpark `mtp.safetensors`, abliterated GSQ-RCO quants |
| AMD ROCm | [TheRock](https://github.com/ROCm/TheRock) | ROCm 10 build toolchain |

## Contributing

Issues and PRs welcome ([`CONTRIBUTING.md`](CONTRIBUTING.md)). Built by **Victor Alcazar** —
<https://victoralcazar.com>. Code MIT, docs CC BY 4.0 ([`LICENSE`](LICENSE)).
