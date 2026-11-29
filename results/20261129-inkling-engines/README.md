# Inkling engine round 2026-11-29: Project Maya v1.1.85, nib v0.4.0, tintero v0.2.1 (paused)

**What**: the next engine round against the production default (`inkling2-mini-unbound-nib` / `262k-nib`, nib
`2e16cf0` + thinking-cap patch): Project Maya v1.1.85 on its own Maya-L file, nib v0.4.0 (DSpark, DFlash2,
`--ubatch 1024`, dense), tintero v0.2.1 with its gfx1100 MTP preset. Asked by the user: "creo que maya es el mejor y
deberia ser el neuvo default, pero probemos tintero y nib y strata despues".

**Status: paused before any comparison.** The user's video render (two VAAPI `ffmpeg` jobs and `tesseract` on the
same GPU, load average 15-32) ran during the session, and the user stopped the round to resume on an idle host. Only
the production baseline finished, under that load. Production is unchanged. The research that followed (no GPU) is in
[`docs/SOURCES-upstream.md`](../../docs/SOURCES-upstream.md#inkling-engines-and-files-2026-11-29), the ranked test plan in
[`docs/models/inkling-2-mini.md`](../../docs/models/inkling-2-mini.md#next-round-plan-2026-11-29).

## What was established

- **Project Maya v1.1.85 loads Maya-L and answers on the RX 7900 XTX**, but only on Arch's generic HIP runtime. With the
  build venv's libraries rocBLAS finds no gfx1100 Tensile files; with `/opt/rocm` 10.1 (CachyOS `hip-runtime-amd`
  10.1-2.1) `maya-ik2` dies with SIGSEGV in `hipStreamCreate`, the known CachyOS alignment bug
  ([`install.md`](../../docs/sop/install.md#known-errors)). `LD_LIBRARY_PATH=<hip_runtime_lib dir>:/opt/rocm/lib` works:
  smoke answer `'17 × 23 = 391.'`, 5 of 7 drafts accepted. No speed number: the first arm was stopped.
- **Every nib build here links CachyOS's `libamdhip64`** (`ldd`: `/opt/rocm/lib/libamdhip64.so.7`). Its random start
  crashes in `hipStreamCreate` / `hipGraphInstantiate` may be that runtime bug; `raw/start-ab.sh` (system vs. fixed
  runtime, alternated) is ready, not run. A second candidate cause, nib's own `wo_c_fused_kernel` grid-barrier
  deadlock on gfx1100, was fixed upstream after v0.4.0 ([sources](../../docs/SOURCES-upstream.md#inkling-engines-and-files-2026-11-29)).
- **Unbound v3 changes the experts, not only attention.** `raw/diff_unbound_versions.py` (one 64 KiB sample from the
  middle of each tensor, nokeepai GGUF rev `accd51aa`): v2.1 Q8_0 and v3 Q8_0 differ in `attn_q/k/v/gate/output` (120),
  `attn_rel` (24), `ffn_gate_up_exps` and `ffn_down_exps` (48, every layer); all other tensors match in the sample
  ([`raw/diff-v21-v3.txt`](raw/diff-v21-v3.txt)). The v3 safetensors keeps experts of layers 0-19 in native NVFP4
  (U8 + F8_E4M3 scales) and 20-23 in MXFP8 (`raw/st_header.py`).
- **nib's sparse attention stops at 263,680 tokens** (`src/engine.cpp:207-222`, `SPARSE_MAX_PAGES = 262144 / page`
  in `include/sparse_global.h:53`); a larger `-c` runs dense only.

## Baseline under load (not comparable to an idle host)

`raw/run.sh nib-prod`: production nib `2e16cf0` + patch, Unbound v2.1 NVFP4-Mixed, DSpark, `--slots 1 -c 262144
--kv-type q8_0 --sparse-pages 224`, sampling temperature 0.6 / top_p 0.95 / top_k 256 / min_p 0, 256 tokens, median of
2, uncached prompts from this repository's docs. Arch's HIP runtime via `LD_LIBRARY_PATH`. Load average 31.9 at start.

| Prompt tokens | 7,824 | 33,175 | 134,655 | 258,407 |
|---|---:|---:|---:|---:|
| Decode tok/s | 113.5 | 114.3 | 112.7 | 106.9 |
| Prefill tok/s | 3,264 | 3,236 | 2,973 | 2,860 |

Raw: [`raw/speed.jsonl`](raw/speed.jsonl), [`raw/conditions.txt`](raw/conditions.txt). One Project Maya row measured
the still-running nib server (the harness was edited mid-arm) and was deleted; `run.sh` now refuses to start an arm
while port 4444 is busy.

## Conditions

| Item | Value |
|---|---|
| Builds | nib `v0.4.0` (`930d82ba`, `/opt/rocm`, gfx1100); tintero `v0.2.1`; Project Maya `v1.1.85` (`-DMAYA_ENABLE_HIP=ON -DMAYA_PREFILL_MMQ=ON`, ggml from llama.cpp `3cf03257`, ROCm 10 TheRock venv) |
| Files | Maya-L NVFP4 `peasantsmith/Inkling-2-Mini-Maya-GGUF` rev `f5bef914` (sha256 `1945d7b2…` checked), DSpark Q8_0 GGUF (`2ec78510…`), refusal direction; `incoai/Inkling-2-Mini-DFlash2` rev `4f9088ea` |
| Configs | `raw/make_configs.py` writes `raw/pmaya-*.json` (`pmaya-setup` = what `maya.py --setup` writes for one 24 GB AMD card: `--draft <dspark> --drafting auto`, `IK2_KV=fp8`) and `raw/tintero-mtp-*.json` (the v0.2.1 gfx1100 MTP preset with our files) |
| Harness | `raw/run.sh <arm> [speed\|quality]`, `raw/queue.sh <arms...>`; `quality` = GSM8K 192 (nib through `--raw`) + needles at ~32K/128K/245K (`--chars-per-token 4.85`) |

## Resume

On an idle host: `raw/queue.sh nib-prod pmaya-on pmaya-rdna nib040 pmaya-off pmaya-setup tintero-mtp-mayal
tintero-mtp-abiray nib040-ub1k nib040-dense`, then `raw/start-ab.sh <nib-dir> 10`, then `raw/run.sh <arm> quality` for
the two or three best. Order and additions: [plan](../../docs/models/inkling-2-mini.md#next-round-plan-2026-11-29).
