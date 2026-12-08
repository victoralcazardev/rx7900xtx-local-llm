# rx7900xtx-local-llm

**262K-context local LLMs on one AMD Radeon RX 7900 XTX (24 GB, gfx1100)**: validated configs, a launcher
and reproducible benchmark evidence for one card, one server. Not a multi-GPU, CUDA, or vLLM/Ollama guide.

[![License: MIT](https://img.shields.io/badge/code%20license-MIT-blue.svg)](LICENSE)
[![License: CC BY 4.0](https://img.shields.io/badge/docs%20license-CC%20BY%204.0-lightgrey.svg)](LICENSE)
[![CI](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml/badge.svg)](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml)

## Default setup (2026-12-08)

| Model | Quant | Engine | Context | Headline numbers |
|---|---|---|---|---|
| Qwen4-35B-A3B abliterated, SC117 | GSQ-RCO `IQ3_XXS` MTP 2026-12-07 (15.54 GB) + CPU vision | [Avalon](https://github.com/freriadoc/Avalon) `bd30fae5f` (build 12446, ROCm 10.2.0) | 262,144, KV `q8_0`/`q8_0`, MTP `n=2`, `-b/-ub 4096`, `--cache-ram 6144`, `--no-mmproj-offload` | **130.6 / 121.7 tok/s** prose (**168.3 / 127.6** code), **4,778 / 4,268 tok/s** prose pp (**4,522 / 4,170** code) at 33K / 259K; coding suite **6/6**; 240K RULER **60/60**; GSM8K **186/192**; needles **16/16**; **0/8** refusals; CPU vision **1.09 s** (0 VRAM); **3,433 MiB** (3.35 GiB) free |

```bash
python3 scripts/launch.py          # serves the default on http://127.0.0.1:8080, OpenAI-compatible
python3 scripts/launch.py --dry-run  # print the command instead of running it
```

Measured on this card:
[`bd30fae5f` A-B-A](results/20261208-avalon-rdna3-update/README.md) ·
[ROCm 10.2 + MTP](results/20261207-qwen4-avalon-rocm102-mtp1207/README.md) ·
[Stage 5 quality](results/20261207-qwen4-quality/README.md) ·
[3-engine shootout](results/20261208-qwen4-3engine-shootout/README.md) ·
[CPU vision](results/20261208-qwen4-vision/README.md) (earlier stages: [`results/INDEX.md`](results/INDEX.md)).
Full flags and open questions: [`docs/STATUS.md`](docs/STATUS.md), [`docs/models/qwen4.md`](docs/models/qwen4.md).

## Setups

| Setup | Alias / profile | Role |
|---|---|---|
| Qwen4-35B-A3B abliterated (SC117) on Avalon | `qwen4-sc117-avalon` / `262k` | **default**: 122–131 prose / 128–168 code tok/s, 4,268–4,778 prose pp, 6/6 coding, 60/60 240K RULER, 0-VRAM CPU vision, 3.35 GiB free ([owner](docs/models/qwen4.md)) |
| Inkling-2-Mini abliterated (huihui-ai) on Nib | `inkling2-mini-huihui-nib` / `262k-nib` | rollback: 98–114 tok/s, 16.6 GiB with vision, GSM8K 47/48 ([owner](docs/models/inkling-2-mini.md)) |

Launch with `python3 scripts/launch.py <alias> --profile <profile>` (one engine serves `:8080`, wired to
`local-262k`). Older configured aliases (Inkling NVFP4 / `maya-ik2`, Qwen3.8-27B on `hip-kvmix`, and
parked Qwen3.8-Flash-Next notes) remain documented in [`docs/STATUS.md`](docs/STATUS.md) and
[`docs/models/`](docs/models/).

## Key findings

- **ROCm/HIP, not Vulkan:** generation is 2-3.5x faster here ([engines.md](docs/measurements/engines.md)).
- **262K fits comfortably in 24 GB** with quantized KV: `q8_0`/`q8_0` on Qwen4 takes 3,474 MiB of KV and
  leaves 3.35 GiB free at `-b 4096 -ub 4096` with 0-VRAM CPU vision (`--no-mmproj-offload`), while
  `--cache-ram 6144` passes a 50-cycle A→B→A soak restoring 97.7–100% of a 180K prompt in 0.87 s median
  ([ROCm 10.2 + MTP](results/20261207-qwen4-avalon-rocm102-mtp1207/README.md),
  [memory.md](docs/measurements/memory.md)).
- **A vendor-port engine beats mainline and challengers:** on Qwen4-35B-A3B, Avalon `bd30fae5f` (ROCm 10.2.0)
  decodes 130.6–168.3 / 121.7–127.6 tok/s and prefills 4,522–4,778 / 4,170–4,268 tok/s at 33K / 259K —
  ahead of llama.cpp b13029 (79–35 tok/s), Project Maya `v1.2.6`/`v1.2.8`, and Strata `0.1.76`
  ([`bd30fae5f` A-B-A](results/20261208-avalon-rdna3-update/README.md),
  [shootout](results/20261208-qwen4-3engine-shootout/README.md),
  [round 2](results/20261208-qwen4-round2-screen/README.md)).
- **272 W cap:** ~6% prefill cost, hotspot 7-8 °C cooler ([thermals-power.md](docs/measurements/thermals-power.md)).

## Quick start

Requires **Python 3.11+** (stdlib only) and the ROCm runtime.

1. **Engine and model.** The default needs an Avalon `gfx1100` ROCm 10.2.0 build, the patched SC117 GGUF
   (file 1 of 2), the ISTA `Q8_0` n-gram table (file 2 of 2), and the BF16 `mmproj` for CPU vision — all
   on NVMe. Build it, or download the prebuilt
   [`avalon-bd30fae5f-rocm10.2-gfx1100`](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/tag/avalon-bd30fae5f-rocm10.2-gfx1100)
   release:

```bash
python3 scripts/build_engine.py --repo https://github.com/freriadoc/Avalon --ref bd30fae5f
```

   Model files, sha256 hashes, and sampling live in [`docs/models/qwen4.md`](docs/models/qwen4.md); prebuilt
   releases and build notes for engines live in [`docs/ENGINES.md`](docs/ENGINES.md).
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
| OS / runtime | CachyOS (Arch-based); ROCm 10.2.0 (`7.17.26434`) side-by-side for Avalon; Arch `hip-runtime-amd` 10.1 for older HIP engines |
| Engines | Avalon `bd30fae5f` (build 12446, ROCm 10.2.0, default; rollbacks `2526ed9b4`, `fb78456b1`); Nib `1b74907` (rollback); older engines in [`ENGINES.md`](docs/ENGINES.md) |

Every layer runs on the GPU, so CPU and RAM barely matter ([`hardware/`](docs/hardware/gpu-7900xtx.md)).

## Credits

| Project / person | Link | What this repository takes |
|---|---|---|
| freriadoc | [Avalon](https://github.com/freriadoc/Avalon) | Qwen4-35B-A3B engine of the default setup |
| SC117 | [Qwen4 abliterated GSQ-RCO](https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF) | Abliterated `IQ3_XXS` and 2026-12-07 MTP patch |
| ISTA-DASLab | [Qwen4 GSQ-RCO](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) | GSQ-RCO quants, `Q8_0` n-gram table, and BF16 `mmproj` |
| Qwen | [Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) | Base model |
| ggml-org llama.cpp | [llama.cpp](https://github.com/ggml-org/llama.cpp) | Upstream engine base and `hip*` builds |
| Chromadera, huihui-ai | [nib](https://github.com/Chromadera/nib), [huihui-ai](https://huggingface.co/huihui-ai) | Inkling-2-Mini rollback engine and abliterated GSQ-RCO quant |
| AMD ROCm | [TheRock](https://github.com/ROCm/TheRock) | ROCm 10.2.0 build toolchain and runtime |

Credits for archived and evaluated setups (Project Maya, Strata, `maya-ik2`, older builds) live in
[`docs/ENGINES.md`](docs/ENGINES.md) and [`docs/SOURCES.md`](docs/SOURCES.md).

## Contributing

Issues and PRs welcome ([`CONTRIBUTING.md`](CONTRIBUTING.md)). Built by **Victor Alcazar** —
<https://victoralcazar.com>. Code MIT, docs CC BY 4.0 ([`LICENSE`](LICENSE)).
