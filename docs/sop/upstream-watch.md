# SOP: upstream watch (find, triage and adopt what the sources changed)

Run this at the start of every session that aims to improve the inference setup, and before changing an engine,
a model file or a profile. Every source below can ship a new version, kernel, flag or file on any day; this list is
how nothing is missed and nothing is adopted without a measurement.

This file owns the **watch list and its "last checked" state**. It does not own claims or numbers: a third-party
claim goes to [`SOURCES.md`](../SOURCES.md), a measurement to `results/`, a decision to
[`DECISIONS.md`](../DECISIONS.md) (see [`STYLE.md`](../STYLE.md) §8). Individual PRs and issues to re-check live in
[`ENGINES-EXPERIMENTS.md`](../ENGINES-EXPERIMENTS.md#upstream-watchlist-2026-09-29) (engines) and the model docs'
resume triggers; this list points at them, it does not copy them.

## Routine

1. **Collect.** For each row of the watch list, list what is new since its "Last checked" ref with the command in
   [Commands](#commands): commits on the watched branch, releases, the state of the watched PRs and issues, new
   Hugging Face files. Many sources at once: give each scout a group of rows and the exact refs; a scout's summary
   is a hypothesis until its citations are read in the primary source (`AGENTS.md`, evidence discipline).
2. **Triage** each novelty into one of four outcomes:

   | Outcome | When | Where it goes |
   |---|---|---|
   | Ignore | Does not touch our GPU (gfx1100), our models, our engines or our flags | Nothing (the "last checked" update covers it) |
   | Note | Relevant claim, but no cheap test or no expected gain | One row in `SOURCES*.md` with its evidence status |
   | Test | Plausible gain for this setup and a test fits one session | A `results/` run following the matching SOP ([`update-engine.md`](update-engine.md), [`measure-backend.md`](measure-backend.md), [`new-model.md`](new-model.md)); check [`TRIED.md`](../TRIED.md) first, it may already have lost |
   | Adopt | A test on this machine is equal or better on every gate (speed at each depth, quality, VRAM, tool calls) | `models.toml` / `local.toml`, STATUS, DECISIONS, CHANGELOG, after the user's OK |

   Rank the "Test" items by expected gain per effort, as in the
   [2026-11-23 round](../../results/20261123-inkling-round/README.md#next-cheap-improvements-prioritized-scouts-2026-11-23-not-yet-measured-here).
3. **Record.** Update "Last checked" (date and ref) of every row you checked, in the same commit as the notes.
   A retest trigger that fired goes to the owner doc's open questions or straight into a test.

## Watch list

Last-checked refs are the newest the repository recorded; a row with only a date was reviewed, not pinned.

| Source | What to watch | Last checked | Why / retest trigger |
|---|---|---|---|
| [GodGMN/tintero](https://github.com/GodGMN/tintero) `main` (was `GodGMN/maya-inkling-mini` `hip-port`, renamed) | Commits on `src/ik2/`, `serve/`, `docs/HIP-PORT.md`, `docs/inkling2-mini/ik2-mini-gfx1100.json` | 2026-12-06: `dfd4a9081` (PR #95 Qwen4 native CUDA offload; HIP remains Inkling-only). 2026-12-01: **v0.3.0** (`0e4639c4`); PR #60 (`bd37e619`) measured, not adopted ([round](../../results/20261201-huihui-gsqrco-tintero-nib/README.md)) | Our Inkling engine. New `IK2_*` options, kernels, loop guard, drafter changes; retest Qwen4 only if a HIP Qwen4 path lands ([ENGINES](../ENGINES.md)) |
| [alesha-pro/maya-inkling-mini](https://github.com/alesha-pro/maya-inkling-mini) `main` | Commits, README numbers | 2026-12-01: unchanged at `262540e4` (CUDA GSQ-RCO MMA, `--ablate`) | CUDA origin of fixes the port has not picked up (`IK2_SLOT_KEEP`, tool parser) |
| [mw00/project-maya](https://github.com/mw00/project-maya) | Releases, `CHANGELOG.md`, `src/qwen4moe/`, `src/ik2/`, `docs/QWEN4.md`, `docs/AMD_MAYA.md` | 2026-12-08 (Round 2): **v1.2.8** (`78a56599`, `MAYA_Q4_GPU_MOE_WIDE` + experimental >80-CU `MAYA_Q4_GPU_SCALE`) fail-fast probed on 96-CU `gfx1100` (`SC117 IQ3_XXS`): `GPU_SCALE=on` lifts 33K pp +25.4% (`2,181` vs. `1,739`) at `94.3` tg, still -54.4% pp / -27.8% tg behind Avalon `bd30fae5f` ([Round 2 screen](../../results/20261208-qwen4-round2-screen/README.md)); earlier **v1.2.6** full shootout ([shootout](../../results/20261208-qwen4-3engine-shootout/README.md)) | Qwen4 alternative engine candidate (retest if HIP prefill/decode closes the gap to Avalon and fixes the 228K needle miss) and Inkling upstream |
| [ggml-org/llama.cpp](https://github.com/ggml-org/llama.cpp) | Releases and the PR list in [`update-engine.md`](update-engine.md#re-validation-cycle-run-this-whenever-llamacpp-cuts-a-new-release); Qwen4 PRs #33682, #33695, #33873; Inkling PRs #32773, #32695, #32883, #32898, #32948 | 2026-12-06: **b13033** (`8e821c729`; #32867 HIP dpp warp prefix sum; open Qwen4 PRs #33682 sparse FA q8_0, #33695 DFlash2, #33873 QSA indexer bypass). b13029 measured and dropped vs. Avalon ([stage 1](../../results/20261206-qwen4-engine-screen/README.md)) | Upstream base; retest Qwen4 when #33682 or #33695 lands on HIP |
| [GodGMN/llama.cpp](https://github.com/GodGMN/llama.cpp) `inkling-rdna3` | Commits, `docs/inkling-rdna3.md` | `cb0e46960` (2026-11-22) | `hip-inkling` engine (fallback for Inkling) |
| [unslothai/llama.cpp](https://github.com/unslothai/llama.cpp) | PR #386 (banded-FA quantized KV) | 2026-11-22 | Inkling quantized KV upstream |
| [JakeATX/llamAmpere](https://github.com/JakeATX/llamAmpere) | Releases, Inkling presets (`24ink`), drafter notes, any HIP path | 2026-11-24, v0.7.4 (CUDA only; [review](../SOURCES-community.md#atomic-engine-and-llamampere-v074-inkling-posts-2026-11-24)) | CUDA reference for what an Inkling drafter gains (127-136 tok/s at 100K on a 3090); retest the `maya-ik2` drafter when the port replaces `hipblasSgemv` in the fold |
| [Niko1221/Strata](https://github.com/Niko1221/Strata) | Releases, `strata-q4-lite`, `strata-inkling`, gfx11 issues (#6685, #6791) | 2026-12-08 (Round 2): **v0.2.29** (`strata-feed.json` verified) still pins `q4_lite` `hip-rx7900` to **`0.1.76` (`v0.2.28`)** (`0.1.77` is NVIDIA CUDA-only); `0.1.76` already benchmarked at 262K on SC117 `IQ3_XXS` — loses to Avalon (-18%..-34% tg, -49%..-64% pp, 17.4 GiB host RSS; [shootout](../../results/20261208-qwen4-3engine-shootout/README.md)) | Alternative engine; retest when a `≥0.1.77` AMD HIP `rx7900` tarball cuts host RSS and closes the 262K gap, or posts a gfx1100 Inkling number |
| [freriadoc/Avalon](https://github.com/freriadoc/Avalon) | Releases, Qwen4 fixes on gfx1100, issues #106/#110/#108, PR #109 | 2026-12-08 (Round 2): `main` **`bd30fae5f`** (b12446, ROCm 10.2.0, `FA` 22/22, `GDN` 98/98) **adopted** after beating `2526ed9b4` in all 8 A-B-A cells (+4.97% mean; +8.4%/+3.3% prose pp, +4.3%/+5.1% prose tg, 16/16 needles; opt-in `GDN C64/F16/O16` rejected; [Round 2 A-B-A](../../results/20261208-avalon-rdna3-update/README.md)); `#106`/`#110` remain open upstream. Rollbacks: `2526ed9b4` (ROCm 10.2), `fb78456b1` (ROCm 10.1) | Adopted engine of the Qwen4 default (`bd30fae5f`); watch `#106`/`#110` fixes and `moe-f16` `IQ3_S`/`IQ3_XXS` support |
| [nicejunjie/Strata-rdna3](https://github.com/nicejunjie/Strata-rdna3) | `main` commits on the Qwen4 long-context path (`TODO(q4ctx)`, elastic K/V), README Qwen4 table, issues from <=32 GB hosts | 2026-12-09: `e3c8f4b` (doc-only; Qwen4 marked WIP). 182.9 / 236.3 tok/s at 256K on a 128 GB host; non-resident replies differ 34-37/46; not run here ([backlog B5](../ENGINES-EXPERIMENTS.md#qwen4-speed-backlog-2026-12-09-waiting-on-upstream)) | Trigger for B5: exactness closed and a <=32 GB Qwen4 DFlash2 report |
| [freriadoc/Qwen4-35B-A3B-Avalon-GGUF](https://huggingface.co/freriadoc/Qwen4-35B-A3B-Avalon-GGUF) | Avalon-packed `IQ4_K`/`IQ5_K`/`IQ6_K` quants (or any abliterated Avalon-format fork) | 2026-12-08 (Round 2): tested `Avalon-IQ4K` (5.09 bpw, 36.44 GiB) on 24 GB VRAM / 31.25 GiB RAM — **not adopted** (96.8% GPU expert-cache hit at `--cache-ram 0`, but `--cache-ram 4096` thrashes `zram0` +11.2 GiB / 941K `majflt` / 33 s restore; viable on 64 GB RAM; [trial](../../results/20261208-qwen4-avalon-iq4k/README.md)). Still no abliterated Avalon-format quant on HF (`DefaultDF`/`Qwara` 0/40 layers on `moe-f16.cu`; [screen](../../results/20261208-qwen4-round2-screen/README.md)) | Retest only on a ≥64 GB RAM host or if an abliterated ~16–20 GB Avalon-packed `IQ3_K`/`IQ4_K` quant appears |
| [jordan01236/strata-qwen4](https://github.com/jordan01236/strata-qwen4) | RDNA3 Qwen4 numbers, GSQ-RCO support | 2026-12-06 (evening): `a0afda2f0` (UD-Q8_K_XL ladder added; 7900 XT `UD-IQ3_XXS` 140–176 tg / ~3,400 pp self-reported; Unsloth only) | Unofficial Strata fork; possible Qwen4 decode reference |
| [simplexai-labs/PolyStrata](https://github.com/simplexai-labs/PolyStrata) | A gfx1100 Qwen4 run | 2026-12-08: `v0.2.20-poly.12` (2026-12-07; CUDA/Metal updates, `--draft-head-q4`; `gfx1100` 262K still unmeasured; Unsloth only) | Cross-engine speed and DFlash2-on-HIP reference |
| [jesdga95/basalt](https://github.com/jesdga95/basalt) | Any ROCm/HIP path | 2026-12-06: Blackwell-only ("compute capability 12.0", CUDA 13); Qwen4 in 0.7.0, 0.7.0 fix on main `97c10413a` | Only worth a row if a HIP path appears |
| llama.cpp forks in [`SOURCES-community.md`](../SOURCES-community.md#llamacpp-fork-survey-2026-10-02) (ik_llama.cpp, RDNA-FAST, rdna-boosts, beellama, turboquant, kvmem) | Commits touching HIP / FA / KV / MTP | 2026-10-02 to 2026-11-06 (reviewed) | Kernel ideas for gfx1100 |
| Hugging Face: [thinkingmachines/Inkling-2-Mini](https://huggingface.co/thinkingmachines/Inkling-2-Mini) card and `mtp.safetensors` | Card sampling, context, drafter revision | 2026-12-01: rev `fcd43a4241` (2026-11-30, README links to llama.cpp/Unsloth/NIM only); `mtp.safetensors` unchanged (`b85c3cfa`) | Card values win over GGUF metadata (`AGENTS.md`) |
| [Chromadera/nib](https://github.com/Chromadera/nib) | Commits; fixes for `nib bench` and the no-`--mtp` server crash; an unbounded-sampling fast path | 2026-12-06: **v0.5.1** (`a017871ea`: PR #18/#20 merged, multi-slot DFlash2+DSpark; still Inkling-2-Mini only). 2026-12-01: `1b74907e` + PR #20 + thinking-cap adopted ([round](../../results/20261201-huihui-gsqrco-tintero-nib/README.md)) | Rollback Inkling engine; no Qwen4 support |
| [degenmeowster/Inkling-2-Mini-Nib-Pack](https://huggingface.co/degenmeowster/Inkling-2-Mini-Nib-Pack) | Re-uploads of the NVFP4-Mixed file (sha256 `304d4fe3…`) | 2026-12-01: unchanged (`db8679a605`, 2026-11-26) | Base NVFP4-Mixed pack + `mtp.safetensors` + `mmproj` |
| [nokeepai/Inkling-2-Mini-Unbound](https://huggingface.co/nokeepai/Inkling-2-Mini-Unbound) (+ `-GGUF`) | New versions after v3.1; which tensors they edit | 2026-12-01: unchanged at **v3.1** (`6b0dba38f6`, 2026-11-29) | Optional NVFP4 graft source for `inkling2-mini-unbound-nib` |
| Hugging Face quant survey (`base_model:quantized:thinkingmachines/Inkling-2-Mini`, `finetune:`) | New uncensored / abliterated / better quants (Huihui, Abiray, bartowski Unbound, Unsloth, ggml-org) | 2026-12-01: [`huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF`](https://huggingface.co/huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF) (rev `6d8e0e40`, layers 8–12 non-expert ablated) — `GSQ-RCO/Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf` (sha256 `2c687e58…`, 11.43 GB) **adopted** as default on Nib (16.6 GiB w/ vision, 6.9 GiB free, 98–114 tok/s, GSM8K 47/48, needles 16/16; [round](../../results/20261201-huihui-gsqrco-tintero-nib/README.md)) | Expert and head types must run natively on Nib; bench + GSM8K + needles + refusals |
| [ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF](https://huggingface.co/ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF) | New files, an uncensored variant, engine support beyond llama.cpp | 2026-12-01: unchanged (`f0da109763`, 2026-11-26); Huihui's GSQ-RCO folder ablates this file directly | Base GSQ-RCO quant |
| Hugging Face: Qwen ([`author=Qwen`](https://huggingface.co/api/models?author=Qwen&search=Qwen4)) | Any `Qwen4*` repository; on release its card's sampling, native context, attention layout and MTP head | 2026-12-06 (evening): still only `Qwen/Qwen4-35B-A3B` and `-FP8` (2026-12-03); no dense 27B or Flash open weights yet | Retest trigger: any new `Qwen4*` repo from the Qwen author. Day-one plan: [`models/qwen4.md`](../models/qwen4.md), [`new-model.md`](new-model.md#qwen4-day-one-checklist) |
| Hugging Face: ISTA-DASLab ([`author=ISTA-DASLab&search=Qwen4`](https://huggingface.co/api/models?author=ISTA-DASLab&search=Qwen4)) | Any Qwen4 GSQ-RCO or MoESQ quant, `mmproj` | 2026-12-08: `mmproj-Qwen4-35B-A3B-BF16.gguf` (0.90 GB, sha256 `93d26db1...`) **adopted** for 0-VRAM CPU vision (`--no-mmproj-offload`, 1.09 s wall; [vision](../../results/20261208-qwen4-vision/README.md), [sources](../SOURCES-upstream.md#qwen4-rocm-102-3-engine-shootout-and-vision-2026-12-0708)); quants (`IQ2_S`/`Q2_K_XL`/`IQ3_XXS`/`IQ3_S`) + n-gram `Q8_0` (sha256 `537fac73...`) unchanged | Qwen4 quant, n-gram table and vision projector source |
| [SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF](https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF) | MTP patches, updated `IQ3_XXS` or abliterated `IQ3_S` | 2026-12-08: MTP 2026-12-07 patch (`e45bb952`, `IQ3_XXS-mtp-20261207.bin`, patched shard 1 sha256 `8c10000e...`) **adopted** (148.0 tok/s 4-cell mean, 186/192 GSM8K, 6/6 coding suite, 60/60 Spanish RULER; [Wave 3](../../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md), [Stage 5](../../results/20261207-qwen4-quality/README.md), [sources](../SOURCES-upstream.md#qwen4-rocm-102-3-engine-shootout-and-vision-2026-12-0708)) | Adopted default Qwen4 weights |
| [unsloth/Qwen4-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) | External MTP drafts (`MTP/`), UD quant updates | 2026-12-08: `MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf` (commit `400b9113`, sha256 `09ee7bbe...`) tested on Avalon (`-md`, -18.0% even with `-ngld all`) and Maya (`--mtp`, slower + 1,208 MiB free VRAM) — slower on both, not adopted ([Wave 3](../../results/20261207-qwen4-avalon-rocm102-mtp1207/README.md), [shootout](../../results/20261208-qwen4-3engine-shootout/README.md), [sources](../SOURCES-upstream.md#qwen4-rocm-102-3-engine-shootout-and-vision-2026-12-0708)) | External MTP draft reference and fallback UD quant source |
| Hugging Face: [harness-hub](https://huggingface.co/harness-hub) | A `Qwen4-35B-A3B-pi-adapted` LoRA (same series as the Qwen3.8-27B and Inkling-2-Mini pi adapters) | 2026-12-06 (evening): still none for Qwen4 (`[]`); `huihui-ai` also `[]` | Pi harness adapter for the Qwen4 comparison |
| Hugging Face: [lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF](https://huggingface.co/lavendercomputing/Qwen4-35B-A3B-abliterated-GGUF) | New quants, a capability benchmark | 2026-12-06: one Q8_0-based n-gram IQ4_NL set, refusal numbers only (98.1% → 1.0%, KL 0.058) | Uncensored fallback if the ISTA file refuses |
| Model and quant repos of the setups in use ([STATUS](../STATUS.md)) | New quants, card changes | per [`new-model.md`](new-model.md) | Setups |
| ROCm Python wheels, `https://stable.repo.amd.com/rocm/whl-next/` | New `rocm` / `rocm-sdk-*` versions (10.1.0, 10.2.0 listed on 2026-11-23); the per-arch `rocm-sdk-device-gfx1100` package | 2026-11-23 (we build with 10.0.0; `rocm-sdk-device-gfx1100` 10.0.0 used privately for the drafter test) | Build toolchain of every own engine; a newer SDK needs a rebuild and an A/B |
| CachyOS kernel, `linux-firmware`, Arch `rocm` / `rocblas` / `hip-runtime-amd` | Package versions | 2026-11-30: #16099 is still open (2026-11-24), so ROCm 10.2.0 ships without the CachyOS alignment fix; Arch `extra` has `hip-runtime-amd` 10.1-2 and `extra-testing` 10.2-1 ([sources](../SOURCES-upstream.md#inkling-engines-and-files-2026-11-30)). 2026-11-29 (evening): unchanged — #16099 still open, Arch `extra-testing` still 10.2-1, `extra` 10.1-2 ([sources](../SOURCES-upstream.md#engines-and-qwen4-delta-2026-11-29-evening)). 2026-11-29: kernel 7.3.6-1, `hip-runtime-amd` 10.1-2.1 still unfixed (rocm-systems #16099 open; Arch `extra-testing` has 10.2-1), and every nib build links it. 2026-11-23: kernel 7.3.5-2, `rocblas` 10.1-2 | Runtime under every engine ([install](install.md#known-errors)) |
| Playbooks: [alesha-pro/inference-optimization-playbook](https://github.com/alesha-pro/inference-optimization-playbook) (local copy `.agents/skills/inference-optimization-playbook`), [sybil-solutions/inference-optimisation-skill](https://github.com/sybil-solutions/inference-optimisation-skill) | New chapters or verdicts | 2026-12-02 (Sybil `fda968e`) / 2026-11-22 (playbook) | Hypotheses to test, never settings to copy |
| Host ROCm / rocBLAS / kernel-driver major version | The measured card baseline: [`hw_ceilings.hip`](../../results/20261202-hw-ceilings-272w/raw/hw_ceilings.hip) and its [`measurements.json`](../../results/20261202-hw-ceilings-272w/raw/measurements.json) | 2026-12-02, ROCm 10.1 | A major bump rebuilds and re-runs [`raw/run.sh`](../../results/20261202-hw-ceilings-272w/raw/run.sh) and updates [`ceilings.md`](../measurements/ceilings.md) before any comparison ([procedure](optimize-setup.md#re-run-the-hardware-baseline-after-a-major-version)) |

Add a row when a session starts depending on a new source; drop a row (with a DECISIONS line) when we stop using what
it feeds.

## Commands

```bash
# git sources: fetch, then what is new since the last-checked ref (keep a clone per engine under the engines root)
git -C <clone> fetch --all --prune
git -C <clone> log --oneline <last-checked>..origin/<branch>
git -C <clone> diff --stat <last-checked> origin/<branch> -- src/ serve/ docs/   # where the change lands
# GitHub releases, PRs, issues
gh release list -R <owner/repo> --limit 5
gh pr view <n> -R <owner/repo> --json state,mergedAt,updatedAt,title
gh pr list -R <owner/repo> --search '<topic>' --state all --limit 10
# Hugging Face: quants of a base model, newest first
curl -s 'https://huggingface.co/api/models?filter=base_model:quantized:<org/model>&sort=lastModified&limit=30' \
  | python3 -c 'import json,sys;[print(m["lastModified"][:10],m["id"]) for m in json.load(sys.stdin)]'
# ROCm wheels available for gfx1100
curl -s https://stable.repo.amd.com/rocm/whl-next/rocm-sdk-device-gfx1100/ | grep -o 'rocm_sdk_device_gfx1100-[0-9.]*-py3-none-linux_x86_64.whl'
```

A closed PR is not always unmerged: maintainers sometimes merge locally (project-maya #1154 went into v1.1.75 as a
squash). Read the closing comment before treating it as rejected.
