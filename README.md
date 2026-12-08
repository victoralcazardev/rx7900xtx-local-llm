# rx7900xtx-local-llm

**262K-context local LLMs on one AMD Radeon RX 7900 XTX (24 GB, gfx1100).** Validated configs, a
launcher, prebuilt ROCm engines and reproducible benchmarks for one card and one server. Not a
multi-GPU, CUDA, or vLLM/Ollama guide.

[![CI](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml/badge.svg)](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml)
[![Engine release](https://img.shields.io/github/v/release/victoralcazardev/rx7900xtx-local-llm?label=engine)](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/latest)
[![Code: MIT](https://img.shields.io/badge/code-MIT-blue.svg)](LICENSE)
[![Docs: CC BY 4.0](https://img.shields.io/badge/docs-CC%20BY%204.0-lightgrey.svg)](LICENSE)

## Default setup (2026-12-08)

**Qwen4-35B-A3B abliterated** (SC117 GSQ-RCO `IQ3_XXS` + MTP, 15.54 GB) on
**[Avalon](https://github.com/freriadoc/Avalon) `bd30fae5f`** (ROCm 10.2.0), 262,144 context, KV
`q8_0`/`q8_0`, 0-VRAM CPU vision. Alias `qwen4-sc117-avalon`, profile `262k`.

| Metric (272 W) | 33K | 259K |
|---|---:|---:|
| Decode, prose / code (tok/s) | **130.6** / 168.3 | **121.7** / 127.6 |
| Prefill, prose / code (tok/s) | **4,778** / 4,522 | **4,268** / 4,170 |

| Quality and headroom | Result |
|---|---|
| Coding suite · 240K Spanish RULER | **6/6** · **60/60** |
| GSM8K · needles · refusals | **186/192** · **16/16** · **0/8** |
| CPU vision · free VRAM | **1.09 s** (0 VRAM) · **3.35 GiB** |

Evidence: [A-B-A](results/20261208-avalon-rdna3-update/README.md) ·
[ROCm 10.2 + MTP](results/20261207-qwen4-avalon-rocm102-mtp1207/README.md) ·
[quality](results/20261207-qwen4-quality/README.md) ·
[engine shootout](results/20261208-qwen4-3engine-shootout/README.md) ·
[vision](results/20261208-qwen4-vision/README.md) · [all runs](results/INDEX.md).
Flags and open questions: [`docs/STATUS.md`](docs/STATUS.md).

## Quick start

Requires **Python 3.11+** (stdlib only) and a ROCm 10.2.0 runtime.

1. **Engine**: download the prebuilt
   [`avalon-bd30fae5f-rocm10.2-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/avalon-bd30fae5f-rocm10.2-gfx1100)
   release, or build it with
   `python3 scripts/build_engine.py --repo https://github.com/freriadoc/Avalon --ref bd30fae5f`.
2. **Model**: the SC117 GGUF, the ISTA `Q8_0` n-gram table and the BF16 `mmproj`, on NVMe (files and
   sha256 in [`docs/models/qwen4.md`](docs/models/qwen4.md)).
3. **Configure and launch**:

```bash
cp local.example.toml local.toml && $EDITOR local.toml   # models_root + engine paths
python3 scripts/check-sync.py          # validate models.toml + local.toml
python3 scripts/launch.py --dry-run    # print the command
python3 scripts/launch.py              # OpenAI-compatible server on http://127.0.0.1:8080
```

Keep the 272 W cap ([power-cap.md](docs/sop/power-cap.md)); more in
[launch-model.md](docs/sop/launch-model.md).

## Setups

| Alias / profile | Role |
|---|---|
| `qwen4-sc117-avalon` / `262k` | **Default** ([owner](docs/models/qwen4.md)) |
| `inkling2-mini-huihui-nib` / `262k-nib` | Rollback: Inkling-2-Mini on Nib ([owner](docs/models/inkling-2-mini.md)) |

Run another with `python3 scripts/launch.py <alias> --profile <profile>`. Older aliases are listed
in [`docs/STATUS.md`](docs/STATUS.md).

## Key findings

- **ROCm/HIP, not Vulkan**: 2–3.5x faster generation ([engines.md](docs/measurements/engines.md)).
- **262K fits in 24 GB** with `q8_0` KV, and `--cache-ram` restores a 180K prompt in under a second
  ([memory.md](docs/measurements/memory.md)).
- **A vendor-port engine wins**: Avalon beats llama.cpp mainline, Project Maya and Strata on Qwen4
  ([shootout](results/20261208-qwen4-3engine-shootout/README.md),
  [round 2](results/20261208-qwen4-round2-screen/README.md)).
- **272 W cap**: ~6% prefill cost, hotspot 7–8 °C cooler
  ([thermals-power.md](docs/measurements/thermals-power.md)).

## Where things live

| Path | What |
|---|---|
| `models.toml`, `local.example.toml` | Single source of truth for models, profiles and machine paths |
| `scripts/`, `bench/`, `tests/`, `engine-patches/` | Launcher, benchmarks, stdlib tests, local patches |
| [`docs/STATUS.md`](docs/STATUS.md) | Setups in use, numbers, flags, open questions |
| [`docs/TRIED.md`](docs/TRIED.md) · [`docs/DECISIONS.md`](docs/DECISIONS.md) | What lost · decision log with rollback |
| [`docs/ENGINES.md`](docs/ENGINES.md) · [`docs/models/`](docs/models/) | Engine builds and releases · model owners |
| [`docs/sop/`](docs/sop/) | Runbooks, incl. [optimize-setup](docs/sop/optimize-setup.md) |
| [`docs/measurements/`](docs/measurements/) · [`results/`](results/INDEX.md) | Curated findings · every run with raw data |
| [`docs/hardware/`](docs/hardware/gpu-7900xtx.md) · [`docs/SOURCES.md`](docs/SOURCES.md) · [`docs/STYLE.md`](docs/STYLE.md) | GPU · external claims · writing rules |

## Troubleshooting

- **Hang on resume or frozen desktop**: never suspend with a server loaded (`launch.py` uses
  `systemd-inhibit`); keep VRAM headroom ([coexistence.md](docs/measurements/coexistence.md)).
- **Generation far slower**: Vulkan or dual-backend binary, or CPU fallback
  ([engines.md](docs/measurements/engines.md), [llama.cpp #23199](https://github.com/ggml-org/llama.cpp/issues/23199)).
- **`400 exceed_context`**: provider and launched context disagree; run `python3 scripts/check-sync.py`.
- **Qwen4 HTTP 500 with thinking off**: send `chat_template_kwargs: {"enable_thinking": false}` with
  `reasoning_effort: off`.

## Tested setup

| Component | Spec |
|---|---|
| GPU | AMD Radeon RX 7900 XTX, 24 GB (RDNA3, gfx1100), 272 W cap |
| CPU / RAM | Ryzen 7 5700X (8C/16T), 32 GiB |
| OS / runtime | CachyOS; ROCm 10.2.0 (`7.17.26434`) for Avalon, Arch `hip-runtime-amd` 10.1 for older engines |
| Engines | Avalon `bd30fae5f` (default; rollbacks `2526ed9b4`, `fb78456b1`), Nib `1b74907` ([all](docs/ENGINES.md)) |

## Credits

| Project / person | What this repository takes |
|---|---|
| [freriadoc/Avalon](https://github.com/freriadoc/Avalon) | Engine of the default setup |
| [SC117](https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF) | Abliterated `IQ3_XXS` and 2026-12-07 MTP patch |
| [ISTA-DASLab](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) | GSQ-RCO quants, `Q8_0` n-gram table, BF16 `mmproj` |
| [Qwen](https://huggingface.co/Qwen/Qwen4-35B-A3B) | Base model |
| [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | Upstream engine base and `hip*` builds |
| [Chromadera/nib](https://github.com/Chromadera/nib), [huihui-ai](https://huggingface.co/huihui-ai) | Rollback engine and abliterated Inkling quant |
| [ROCm/TheRock](https://github.com/ROCm/TheRock) | ROCm 10.2.0 toolchain and runtime |

Credits for archived setups live in [`docs/ENGINES.md`](docs/ENGINES.md) and
[`docs/SOURCES.md`](docs/SOURCES.md).

## Contributing

Issues and PRs welcome ([`CONTRIBUTING.md`](CONTRIBUTING.md)). Built by **Victor Alcazar**
(<https://victoralcazar.com>). Code MIT, docs CC BY 4.0 ([`LICENSE`](LICENSE)).
