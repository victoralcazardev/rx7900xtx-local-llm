# rx7900xtx-local-llm

**360K-context local LLMs on one AMD Radeon RX 7900 XTX (24 GB, gfx1100).** Validated configs, a
launcher, prebuilt Linux engines and reproducible benchmarks for one card and one server. Not a
multi-GPU, CUDA, or vLLM/Ollama guide.

[![CI](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml/badge.svg)](https://github.com/victoralcazardev/rx7900xtx-local-llm/actions/workflows/ci.yml)
[![Engine release](https://img.shields.io/github/v/release/victoralcazardev/rx7900xtx-local-llm?label=engine)](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases/latest)
[![Code: MIT](https://img.shields.io/badge/code-MIT-blue.svg)](LICENSE)
[![Docs: CC BY 4.0](https://img.shields.io/badge/docs-CC%20BY%204.0-lightgrey.svg)](LICENSE)

## Default setup (2026-12-12)

**Qwen4-35B-A3B abliterated** (SC117 GSQ-RCO `IQ3_XXS` + MTP, 15.54 GB) on
**`amd-engine`** ([Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine)
`6982072` + [jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx) 17 SC117
patches + Spanish/EN/Code draft shortlist, Rust + Vulkan RADV), **360,448 context**, `q8` KV,
RAM-protected vision. Alias `qwen4-sc117-amd`, profile `360k`.

| Metric (272 W) | 33K | 259K | 337K |
|---|---:|---:|---:|
| Decode, prose / code (tok/s) | **178.9** / 259.5 | **188.4** / 211.1 | **190.3** / 257.8 |
| Prefill, prose / code (tok/s) | **4,119** / 4,274 | **4,349** / 4,342 | **4,221** / 4,247 |

| Quality and headroom | Result |
|---|---|
| Coding suite · Spanish RULER (32K–330K) | **6/6** (191 s, 1.64× vs. Avalon) · **80/80** (326 tok/s @ 330K) |
| Needles (2K–335K) · 160K cache restore | **20/20** · **99.99%** in **0.46 s** |
| RAM-protected vision · warm load · free VRAM | **0.75 s** (206 ms encode) · **5.5 s** · **2.52 GiB** |

Evidence: [amd-engine Vulkan run](results/20261212-qwen4-amd-engine-vulkan/README.md) ·
[Avalon A-B-A](results/20261208-avalon-rdna3-update/README.md) ·
[Avalon quality](results/20261207-qwen4-quality/README.md) · [all runs](results/INDEX.md).
Flags and open questions: [`docs/STATUS.md`](docs/STATUS.md).

## Quick start

Requires **Python 3.11+** (stdlib only) and **Mesa RADV ≥ 26.2.8** (no ROCm runtime needed for the
default `amd-engine`; ROCm 10.2.0 is only needed for the Avalon rollback).

1. **Engine**: download the `amd-engine` prebuilt tarball from
   [Releases](https://github.com/victoralcazardev/rx7900xtx-local-llm/releases) (it also ships
   `draft_vocab_es_q4x.u32`, which the default profile needs beside the binary), or build
   `Maggus407/AMD-XTX-Qwen4-Engine` `6982072` + the 17 SC117 patches +
   [`engine-patches/amd-engine-6982072-sc117-untiered.patch`](engine-patches/amd-engine-6982072-sc117-untiered.patch)
   and generate the shortlist with `draft_vocab --q4x --size 40960 --prior 24000`
   ([`docs/ENGINES.md`](docs/ENGINES.md)).
2. **Model**: the SC117 GGUF, the ISTA `Q8_0` n-gram table and the BF16 `mmproj`, on NVMe (files and
   sha256 in [`docs/models/qwen4.md`](docs/models/qwen4.md)).
3. **Configure and launch**:

```bash
cp local.example.toml local.toml && $EDITOR local.toml   # models_root + engine paths
python3 scripts/check-sync.py          # validate models.toml + local.toml
python3 scripts/launch.py --dry-run    # print the command
python3 scripts/launch.py              # OpenAI + Anthropic server on http://127.0.0.1:8080
```

Test it, then point any OpenAI- or Anthropic-compatible client or coding agent at
`http://127.0.0.1:8080/v1` with a 360,448-token context window:

```bash
curl -s http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"Say hi"}]}'
```

For a ready coding agent with loop breakers, see [`harness/pi/`](harness/pi/README.md). Keep the 272 W cap ([power-cap.md](docs/sop/power-cap.md)); more in
[launch-model.md](docs/sop/launch-model.md).

## Setups

| Alias / profile | Role |
|---|---|
| `qwen4-sc117-amd` / `360k` (`262k`) | **Default**: Qwen4 on `amd-engine` Vulkan RADV ([owner](docs/models/qwen4.md)) |
| `qwen4-sc117-avalon` / `262k` | Rollback: Qwen4 on Avalon ROCm 10.2 (`--lora` path; [owner](docs/models/qwen4.md)) |
| `inkling2-mini-huihui-nib` / `262k-nib` | Rollback: Inkling-2-Mini on Nib ([owner](docs/models/inkling-2-mini.md)) |

Run another with `python3 scripts/launch.py <alias> --profile <profile>`. Older aliases are listed
in [`docs/STATUS.md`](docs/STATUS.md).

## Key findings

- **A bespoke RDNA3 Vulkan engine wins on Qwen4**: hand-tuned Rust + GLSL/SPIR-V kernels deliver
  +52–87% decode speed over Avalon ROCm (179–260 tok/s flat to 337K) and ~8× faster load (5.5 s),
  while ROCm/HIP still beats Vulkan 2–3.5× on `llama.cpp`
  ([results](results/20261212-qwen4-amd-engine-vulkan/README.md),
  [engines.md](docs/measurements/engines.md)).
- **360K untiered `q8` KV fits in 24 GB with vision**: `--vision-reserve 2560` streams excess
  `mmproj` weights from RAM (0.20 s/image) while leaving 2.52 GiB free VRAM; a two-level prefix
  cache restores 160K tokens in 0.46 s.
- **Language-matched draft shortlist matters**: calibrating the 40K draft vocab on Spanish+EN+Code
  lifts cold Spanish decode +70.6% (150.9 → 257.5 tok/s).
- **272 W cap**: ~6% prefill cost, hotspot 7–8 °C cooler
  ([thermals-power.md](docs/measurements/thermals-power.md)).

## Where things live

| Path | What |
|---|---|
| `models.toml`, `local.example.toml` | Single source of truth for models, profiles and machine paths |
| `scripts/`, `bench/`, `tests/`, `engine-patches/` | Launcher, benchmarks, stdlib tests, local patches |
| [`harness/pi/`](harness/pi/README.md) | Ready Pi coding-agent setup for the local server: thinking budget, loop breakers, output cap |
| [`docs/STATUS.md`](docs/STATUS.md) · [`docs/TRIED.md`](docs/TRIED.md) · [`docs/DECISIONS.md`](docs/DECISIONS.md) | What runs now · what lost · why |
| [`docs/ENGINES.md`](docs/ENGINES.md) · [`docs/models/`](docs/models/) · [`docs/sop/`](docs/sop/) | Engine builds and releases · model owners · runbooks |
| [`docs/measurements/`](docs/measurements/) · [`results/`](results/INDEX.md) | Curated findings · every run with raw data |

## Troubleshooting

- **Hang on resume or frozen desktop**: never suspend with a server loaded (`launch.py` uses
  `systemd-inhibit`); keep VRAM headroom ([coexistence.md](docs/measurements/coexistence.md)).
- **Generation far slower**: `llama.cpp` Vulkan or dual-backend binary, or wrong `draft_vocab`
  language ([engines.md](docs/measurements/engines.md), [llama.cpp #23199](https://github.com/ggml-org/llama.cpp/issues/23199)).
- **`400 exceed_context`**: provider and launched context disagree; run `python3 scripts/check-sync.py`.
- **Avalon HTTP 500 with thinking off**: send `chat_template_kwargs: {"enable_thinking": false}` with
  `reasoning_effort: off`.

## Tested setup

| Component | Spec |
|---|---|
| GPU | AMD Radeon RX 7900 XTX, 24 GB (RDNA3, gfx1100), 272 W cap |
| CPU / RAM | Ryzen 7 5700X (8C/16T), 32 GiB |
| OS / runtime | CachyOS; Mesa RADV `26.3.2` (Vulkan 1.4.363) for `amd-engine`; ROCm 10.2.0 (`7.17.26434`) for Avalon |

## Credits

Built on [AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine) (Maggus407),
[7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx) SC117 patches (jarojarojaro-jaro),
[Avalon](https://github.com/freriadoc/Avalon) (freriadoc), the
[SC117](https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF) and
[ISTA-DASLab](https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF) GGUFs of
[Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B),
[llama.cpp](https://github.com/ggml-org/llama.cpp), [nib](https://github.com/Chromadera/nib),
[huihui-ai](https://huggingface.co/huihui-ai) and [ROCm/TheRock](https://github.com/ROCm/TheRock).
Full credits: [`docs/ENGINES.md`](docs/ENGINES.md), [`docs/SOURCES.md`](docs/SOURCES.md).

## Contributing

Issues and PRs welcome ([`CONTRIBUTING.md`](CONTRIBUTING.md)). Built by **Victor Alcazar**
(<https://victoralcazar.com>). Code MIT, docs CC BY 4.0 ([`LICENSE`](LICENSE)).
