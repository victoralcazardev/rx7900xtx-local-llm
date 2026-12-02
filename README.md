# rx7900xtx-local-llm

**262K-context local LLMs on one AMD Radeon RX 7900 XTX (24 GB, gfx1100)**: validated configs, a
launcher and reproducible benchmark evidence for one card, one server. Not a multi-GPU, CUDA, or
vLLM/Ollama guide.

[![License: MIT](https://img.shields.io/badge/code%20license-MIT-blue.svg)](LICENSE)
[![License: CC BY 4.0](https://img.shields.io/badge/docs%20license-CC%20BY%204.0-lightgrey.svg)](LICENSE)
[![CI](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml/badge.svg)](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml)

## Key findings

- **ROCm/HIP, not Vulkan:** generation is 2-3.5x faster here ([engines.md](docs/measurements/engines.md)).
- **262K fits in 24 GB** with quantized KV: Q8_0 + Quest sparse on Nib, paged E4M3 on `maya-ik2`,
  K `q8_0` + V `q5_1` on llama.cpp ([kv-quality.md](docs/measurements/kv-quality.md)).
- **Inkling-2-Mini on Nib (`1b74907` + PR #20):** 114.1 / 109.7 / 97.5 / 98.0 tok/s (16.6 GiB with
  vision, ~6.9 GiB free) on Huihui GSQ-RCO IQ3_S, or 121.2 / 115.9 / 115.6 / 116.4 tok/s
  (pp 3,391–4,150) on Unbound v3.1 NVFP4 ([results](results/20261201-huihui-gsqrco-tintero-nib/README.md)).
- **Qwen3.8-27B speculation (stock GSQ-RCO):** MTP n=3 doubles decode at 240K (23.3 vs. 11.2 tok/s);
  n-gram stacking adds +62% on copy ([speculative.md](docs/measurements/speculative.md)).
- **272 W cap:** ~6% prefill cost, hotspot 7-8°C cooler ([thermals-power.md](docs/measurements/thermals-power.md)).

## Setups

| Model | Quant | Engine | Status | Headline numbers | Owner doc |
|---|---|---|---|---|---|
| Inkling-2-Mini abliterated (huihui-ai) | GSQ-RCO `IQ3_S` | [Nib](https://github.com/Chromadera/nib) `1b74907` + PR #20 | Ready (fallback) | 114.1 / 109.7 / 97.5 / 98.0 tok/s (7.8K–259K), 16.6 GiB w/ vision (~6.9 GiB free); GSM8K 47/48, needles 16/16 | [`20261201`](results/20261201-huihui-gsqrco-tintero-nib/README.md) |
| Inkling-2-Mini Unbound v3.1 (nokeepai) | Nib-Pack NVFP4-Mixed + v3.1 graft | [Nib](https://github.com/Chromadera/nib) `1b74907` + PR #20 | Ready | 121.2 / 115.9 / 115.6 / 116.4 tok/s (pp 3,391–4,150) at 7.8K–259K; GSM8K 48/48 | [`inkling-2-mini.md`](docs/models/inkling-2-mini.md) |
| Inkling-2-Mini uncensored (Abiray) | `IQ4_NL` experts, Q8_0 dense | `maya-ik2` `hip-port` `f472e94` | Ready | 106.1 / 90.0 / 68.9 / 53.6 tok/s (512–262K); GSM8K 187/192 | [`inkling-2-mini.md`](docs/models/inkling-2-mini.md) |
| Qwen3.8-27B abliterated (huihui-ai) | GSQ-RCO `IQ3_S-mtp` | llama.cpp `hip-kvmix` v0.9.0 + patch | Ready | 50.6 / 166.8 / 43.1 tok/s at 64K, 22.12 GiB peak (240K/quality on stock quant) | [`qwen38-27b.md`](docs/models/qwen38-27b.md) |
| Qwen3.8-Flash-Next | Upstream quants | [Strata](https://github.com/Niko1221/Strata) | Parked (no set installed) | 59–65 tok/s warm short, 36.7 at 240K (v0.2.8); NVMe required on 32 GiB RAM | [`strata-qwen-flash-next.md`](docs/models/strata-qwen-flash-next.md) |

Pick an alias with `python3 scripts/launch.py <alias> --profile <profile>`; with no alias it falls
back to `inkling2-mini-huihui-nib` / `262k-nib` (262,144 context). One engine serves `:8080` at a
time. Full flags and evidence live in [`docs/STATUS.md`](docs/STATUS.md) and each owner doc.

## Tested setup

| Component | Spec |
|---|---|
| GPU | AMD Radeon RX 7900 XTX, 24 GB (RDNA3, gfx1100) |
| CPU / RAM | Ryzen 7 5700X (8C/16T), 32 GiB |
| OS / runtime | CachyOS (Arch-based), `hip-runtime-amd` 10.1 (Arch generic runtime for HIP) |
| Engines | [Nib](https://github.com/Chromadera/nib) `1b74907` + PR #20, `maya-ik2` (`f472e94`), llama.cpp v0.9.0 + TILE patch ([`ENGINES.md`](docs/ENGINES.md)) |

Every layer runs on the GPU, so CPU and RAM barely matter ([`hardware/`](docs/hardware/gpu-7900xtx.md)).

## Quick start

Requires **Python 3.11+** (stdlib only) and the ROCm runtime.

1. **Engine & model**:
   - **Inkling-2-Mini (Nib, launcher fallback)**: grab [`nib-1b74907-pr20-rocm10-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/nib-1b74907-pr20-rocm10-gfx1100),
     download `GSQ-RCO/Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf` from
     [`huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF`](https://huggingface.co/huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF),
     plus `mtp.safetensors` ([`thinkingmachines/Inkling-2-Mini`](https://huggingface.co/thinkingmachines/Inkling-2-Mini))
     and optional `mmproj-Inkling-2-Mini-Q8_0.gguf` ([`degenmeowster/Inkling-2-Mini-Nib-Pack`](https://huggingface.co/degenmeowster/Inkling-2-Mini-Nib-Pack)).
   - **Inkling-2-Mini (`maya-ik2`)** or **Qwen3.8-27B (`hip-kvmix`)**: prebuilt releases and download
     steps live in [`docs/ENGINES.md`](docs/ENGINES.md) and each model doc.
2. **Configure, check, launch**:

```bash
cp local.example.toml local.toml && $EDITOR local.toml
python3 scripts/check-sync.py          # validate models.toml + local.toml
python3 scripts/launch.py --dry-run    # print the command for the launcher fallback
python3 scripts/launch.py              # serve on http://127.0.0.1:8080 (OpenAI-compatible)
```

Keep the 272 W cap ([`power-cap.md`](docs/sop/power-cap.md)) and avoid GPU-heavy apps; more in
[`launch-model.md`](docs/sop/launch-model.md).

## Troubleshooting

- **Hang on resume or frozen desktop**: never suspend with a server loaded (`launch.py` uses
  `systemd-inhibit`); keep VRAM headroom ([`coexistence.md`](docs/measurements/coexistence.md)).
- **Generation far slower**: Vulkan or dual-backend binary, or CPU fallback
  ([`engines.md`](docs/measurements/engines.md), [llama.cpp #23199](https://github.com/ggml-org/llama.cpp/issues/23199)).
- **`400 exceed_context`**: provider and launched context disagree; run `python3 scripts/check-sync.py`.

## Credits

| Project / person | Link | What this repository takes |
|---|---|---|
| Chromadera | [nib](https://github.com/Chromadera/nib) | Inkling-only HIP engine (`1b74907` + PR #20), Quest sparse, DSpark, vision |
| ggml-org llama.cpp | [llama.cpp](https://github.com/ggml-org/llama.cpp) | `hip*` builds; PR #30792 `q8_0` KV kernel (Woody-Hu) |
| Project Maya & alesha-pro | [project-maya](https://github.com/mw00/project-maya), [maya-inkling-mini](https://github.com/alesha-pro/maya-inkling-mini) | `maya-ik2` engine family and CUDA original |
| GodGMN | [`maya-ik2` port](https://github.com/GodGMN/tintero) | gfx1100 `maya-ik2` HIP port (`hip-port` `f472e94`) |
| Niko1221 | [Strata](https://github.com/Niko1221/Strata) | Flash-Next MoE engine |
| ISTA-DASLab | [Qwen3.8-27B](https://huggingface.co/ISTA-DASLab/Qwen3.8-27B-GSQ-RCO-GGUF), [Inkling](https://huggingface.co/ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF) | GSQ-RCO quants |
| degenmeowster, nokeepai, Abiray | [Nib-Pack](https://huggingface.co/degenmeowster/Inkling-2-Mini-Nib-Pack), [Unbound](https://huggingface.co/nokeepai/Inkling-2-Mini-Unbound-GGUF), [Uncensored](https://huggingface.co/Abiray/Inkling-2-Mini-Uncensored-GGUF) | NVFP4 pack + `mmproj`, Unbound v3.1 edit, uncensored `IQ4_NL` |
| Thinking Machines, Qwen, huihui-ai | [Inkling-2-Mini](https://huggingface.co/thinkingmachines/Inkling-2-Mini), [Qwen3.8-27B](https://huggingface.co/Qwen/Qwen3.8-27B), [huihui-ai](https://huggingface.co/huihui-ai) | Base models, DSpark `mtp.safetensors`, abliterated GSQ-RCO quants |
| AMD ROCm | [TheRock](https://github.com/ROCm/TheRock) | ROCm 10 build toolchain |

## Repository layout & docs map

- `models.toml`, `local.example.toml` — single source of truth for models/profiles and machine paths.
- `scripts/`, `bench/`, `tests/`, `engine-patches/` — launcher, benchmarks, stdlib tests, local patches.
- [`docs/STATUS.md`](docs/STATUS.md) — setups in use, headline numbers, flags, open questions.
- [`docs/TRIED.md`](docs/TRIED.md), [`docs/DECISIONS.md`](docs/DECISIONS.md) — rejected options; append-only decision log.
- [`docs/SOURCES.md`](docs/SOURCES.md), [`docs/measurements/`](docs/measurements/), [`results/INDEX.md`](results/INDEX.md) — external claims and curated runs.
- [`docs/ENGINES.md`](docs/ENGINES.md), [`docs/models/`](docs/models/), [`docs/hardware/`](docs/hardware/), [`docs/sop/`](docs/sop/), [`docs/STYLE.md`](docs/STYLE.md) — builds, models, GPU, SOPs, rules.
- [`docs/sop/optimize-setup.md`](docs/sop/optimize-setup.md), [`docs/measurements/ceilings.md`](docs/measurements/ceilings.md) — hill-climb procedure (ceilings, lever order, A-B-A, six gates) and the measured 272 W hardware limits.

## Contributing

Issues and PRs welcome ([`CONTRIBUTING.md`](CONTRIBUTING.md)). Built by **Victor Alcazar** —
<https://victoralcazar.com>. Code MIT, docs CC BY 4.0 ([`LICENSE`](LICENSE)).
