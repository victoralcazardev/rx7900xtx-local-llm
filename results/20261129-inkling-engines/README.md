# Inkling engine round 2026-11-29: Project Maya v1.1.85, nib v0.4.0, tintero v0.2.1 (afternoon paused; evening: nib main and PR #18)

**What**: the next engine round against the production default (`inkling2-mini-unbound-nib` / `262k-nib`, nib
`2e16cf0` + thinking-cap patch): Project Maya v1.1.85 on its own Maya-L file, nib v0.4.0 (DSpark, DFlash2,
`--ubatch 1024`, dense), tintero v0.2.1 with its gfx1100 MTP preset. Asked by the user: "creo que maya es el mejor y
deberia ser el neuvo default, pero probemos tintero y nib y strata despues".

**Status: the afternoon stopped before any comparison; the evening compared nib builds only.** The user's video render
(two VAAPI `ffmpeg` jobs and `tesseract` on the same GPU, load average 15-32) ran during the afternoon, and the user
stopped the round to resume on an idle host. Only the production baseline finished, under that load. On the idle host
the evening measured nib `main` and nib PR #18 at 262K ([evening](#idle-host-baseline-and-nib-main--pr-18-2026-11-29-evening))
and PR #18 above 262K, which ended in a GPU reset ([GPU reset](#above-262k-on-nib-pr-18-q7-and-the-gpu-reset)). Project
Maya, tintero and nib v0.4.0 are still unmeasured. Production was unchanged until the 2026-11-30 session, which
switched it to the Abiray v3.1 attention graft
([below](#unbound-v31-gsq-rco-abiray-on-nib-80d96d0-2026-11-30)). The research is in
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

## Idle-host baseline and nib main / PR #18 (2026-11-29 evening)

Host idle (`ffmpeg=0`, load 6.7 at the first start and 1.5-1.7 at the last), one server at a time on `:4444`:
`raw/queue.sh nib-prod nibmain nibpr18` (22:11-22:28). Every arm is `raw/run.sh <arm>`, which starts the server with
`-c 262144 --kv-type q8_0 --sparse-pages 224` and sweeps `depth_http.py --depths 8192 32768 131072 250000 --gen 256
--repeats 2` with sampling temperature 0.6 / top_p 0.95 / top_k 256 / min_p 0 sent with every request (the
`--default-*`, `--host` and `--port` flags of the same line never reached the server: [harness bug](#harness-bug-fixed)).
Arms: **nib-prod** = production `2e16cf0` + thinking-cap patch, **nibmain** = `main` `9c32475` + the same patch,
**nibpr18** = PR #18 `ac6a9b98` unpatched. "Drafter tokens/step" is the mean of the two `mtp` values of a row;
"decode per step" is `tg / mean mtp`.

`nib-prod`, VRAM 98%, `Config` vram 21.17 GiB:

| Depth | Prompt tokens | Prefill tok/s | Prefill vs. prod | Decode tok/s | Drafter tokens/step | Decode per step |
|---|---:|---:|---:|---:|---:|---:|
| 8K | 7,824 | 3,648 | — | 144.1 | 2.51 | 57.3 |
| 33K | 33,415 | 3,304 | — | 118.7 | 1.91 | 62.1 |
| 131K | 136,521 | 2,890 | — | 116.9 | 1.94 | 60.3 |
| 250K | 258,790 | 2,993 | — | 127.9 | 2.16 | 59.2 |

`nibmain`, VRAM 95%, `Config` vram 21.81 GiB:

| Depth | Prompt tokens | Prefill tok/s | Prefill vs. prod | Decode tok/s | Drafter tokens/step | Decode per step |
|---|---:|---:|---:|---:|---:|---:|
| 8K | 7,823 | 3,583 | -1.8% | 133.5 | 2.14 | 62.3 |
| 33K | 33,415 | 3,388 | +2.5% | 112.5 | 1.82 | 62.0 |
| 131K | 136,539 | 3,096 | +7.1% | 111.9 | 1.83 | 61.3 |
| 250K | 258,911 | 3,047 | +1.8% | 121.8 | 2.06 | 59.0 |

`nibpr18`, VRAM 96%, `Config` vram 21.81 GiB:

| Depth | Prompt tokens | Prefill tok/s | Prefill vs. prod | Decode tok/s | Drafter tokens/step | Decode per step |
|---|---:|---:|---:|---:|---:|---:|
| 8K | 7,823 | 3,639 | -0.3% | 132.7 | 2.15 | 61.6 |
| 33K | 33,415 | 3,285 | -0.6% | 111.9 | 1.80 | 62.0 |
| 131K | 136,539 | 3,111 | +7.6% | 114.9 | 1.87 | 61.4 |
| 250K | 258,911 | 3,050 | +1.9% | 110.8 | 1.85 | 60.0 |

Raw: [`raw/speed.jsonl`](raw/speed.jsonl) (last rows of each label), [`raw/conditions.txt`](raw/conditions.txt).

- **Decode per step is equal for the three builds: 57.3-62.3 tok/s** at all four depths. The tok/s spread
  (110.8-144.1) follows drafter acceptance at temperature 0.6, 1.80-2.51 tokens per step, with two samples per depth:
  that is sampling noise, not an engine difference.
- **Prefill**: `main` +2.5% at 33K, +7.1% at 137K, +1.8% at 259K and -1.8% at 7.8K against production; PR #18 +7.6% at
  137K and between -0.6% and +1.9% at the other depths. Both gain in the long-prompt range and lose nothing worth
  acting on at 7.8K.
- **VRAM**: the `Config` line reports 21.17 GiB (prod) against 21.81 GiB (`main`, PR #18) at the same 262,144 context
  and `q8_0` KV, +0.64 GiB. 3 of 3 arms started on the first attempt.
- **Host load, not the build, moves the headline number**: production decoded 144.1/118.7/116.9/127.9 tok/s here
  against 113.5/114.3/112.7/106.9 in the [afternoon run under load](#baseline-under-load-not-comparable-to-an-idle-host).
  Only idle-host numbers are comparable to each other.

## Above 262K on nib PR #18 (Q7) and the GPU reset

`raw/queue-long.sh` (22:28-22:42) runs two arms of the same interface, one server at a time:
`CTX=327680 KV=q8_0 TAG=q8-320k DEPTHS="131072 250000 315000" raw/run.sh nibpr18`, then
`CTX=524288 KV=q4_1 TAG=q41-524k DEPTHS="8192 131072 250000 380000 500000" raw/run.sh nibpr18`; a label in
[`raw/speed.jsonl`](raw/speed.jsonl) is the arm plus `TAG`. The isolation arm that followed used the same interface
with `CTX=327680 KV=q4_1 TAG=q41-320k DEPTHS="250000 315000"`.

| Arm | `-c` | KV | Prompt tokens | Prefill tok/s | Decode tok/s |
|---|---:|---|---:|---:|---:|
| `nibpr18-q8-320k` | 327,680 | `q8_0` | 136,539 | 2,856 | 108.4 |
| | | | 258,911 | 2,068 | 67.1 (reps 30.8 / 103.3) |
| | | | 324,577 | 2,767 | 117.3 |
| `nibpr18-q41-524k` | 524,288 | `q4_1` | 7,823 | 3,640 | 133.3 |
| | | | 136,539 | 3,047 | 115.4 |
| | | | 258,911 | — | **fault** |
| `nibpr18-q41-320k` | 327,680 | `q4_1` | 258,911 | 3,022 | 123.1 |
| | | | 324,577 | 2,988 | 114.8 |

The 524K arm started at `max_ctx=524288`, `vram=22.58 GiB`, 32 register slots for 8,192 pages, with `Device VRAM:
23.06 / 23.98 GiB used (0.93 GiB free; app=22.58 GiB: llm=21.90 + mtp=0.68 + vision=0.00)`. On the 258,911-token
prompt (third depth of the sweep) the server logged
`Memory access fault by GPU node-1 (Agent handle: 0x55ae8610e7c0) on address 0x15000000000. Reason: Page not present
or supervisor privilege.` and died with a core dump (`_tmp/r1129/serve-nibpr18-q41-524k-fault.log`, local). The kernel
at 22:41:58: `[gfxhub] page fault (src_id:0 ring:88 vmid:8 pasid:4149)`, faulting client `SQC (inst) (0x9)`,
`PERMISSION_FAULTS: 0xb`, `sq_intr: error ... type 2`; at 22:42:00 `MES failed to respond to msg=REMOVE_QUEUE` ->
`MES might be in unrecoverable state, issue a GPU reset` -> `GPU reset begin!. Source: 3`, `MODE1 reset`,
`GPU reset succeeded`, `VRAM is lost due to GPU reset!` (22:42:01). The desktop lost the windows it had open: Brave's
context and the user's Herdr window were gone while `herdr-app` (pid 3783) kept running. During the isolation arm
that followed, kwin hit a second reset at 22:46:27 (`ring gfx_0.0.0 timeout, signaled seq=10492117, emitted
seq=10492119` -> `Ring gfx_0.0.0 reset succeeded`, then `EGL_BAD_CONTEXT`), after 85-110 s prefills on the just-reset
desktop GPU.

- **The fault needs `-c 524288`, not `q4_1`**: the same `q4_1` KV at `-c 327680` ran the 259K and 325K depths with no
  fault (3,022 / 2,988 prefill, 123.1 / 114.8 tok/s). It is tied to CTX 524,288 and the 0.93 GiB of free VRAM there.
- **The 67.1 tok/s at 259K on the `q8_0` arm is one bad repetition** (30.8 / 103.3) with its prefill also low
  (2,068 against 2,767 at 325K). `conditions.txt` records `ffmpeg=1` for that arm, a render started at 22:28, so GPU
  contention is the candidate; the dip is not reproducible on demand and stays unexplained.
- **PR #18 (`ac6a9b98`) is not safe on gfx1100 at 524K.** 320K works (both KV types), 524K faulted and hard-reset the
  GPU. The arm is parked until upstream fixes it or a gfx1100 report settles the cause; the report to
  [PR #18](https://github.com/Chromadera/nib/pull/18) is written but pending the user's OK to publish.
- **Never run above 262K while the desktop is in use**: both resets cost the user windows and a Wayland ring reset.

## Start reliability and quality of nib main at 262K (2026-11-29 evening)

Run only at the production 262K after the GPU reset (user: "Seguir, solo pruebas seguras").

**Start A/B** (`raw/start-ab.sh ~/IA/Motores/src/nib-9c32475 10`, 22:50-22:54): one start = `nib serve` with the
production flags, one 8-token request, stop; the two HIP runtimes alternate.

| Runtime | Starts up | Failed |
|---|---:|---:|
| CachyOS `hip-runtime-amd` 10.1-2.1 (`/opt/rocm/lib`, what the binary links) | 5/10 | 5 (all `exit 139`, SIGSEGV right after `[InklingEngine] Ready!`) |
| Arch generic 10.1 (`LD_LIBRARY_PATH=<arch hip_runtime_lib dir>:/opt/rocm/lib`) | **10/10** | 0 |

Raw: [`raw/start-ab.txt`](raw/start-ab.txt). This confirms the hypothesis of the afternoon (L5 of the round): the random
nib start crashes are the CachyOS runtime bug ([install](../../docs/sop/install.md#known-errors), rocm-systems #16099), not
nib. Production `2e16cf0` showed 0/15 start failures on the CachyOS runtime in earlier runs, so the bug's rate depends on
the build; every arm of this round ran on the Arch runtime (`run.sh` `HIPLIB`).

**Quality** (`raw/run.sh nibmain quality`, Arch runtime, greedy):

| Check | nib main `9c32475` + patch | Production `2e16cf0` ([trial](../20261124-nib-trial/README.md)) |
|---|---|---|
| GSM8K 192 (`--raw`, 4,096 tokens) | **186/192** (6 wrong, all `finish: stop`, 0 truncated) | 187/192 |
| Needles, 3 cases x 4 at ~41K / ~164K tokens | 12/12, 12/12 | 35/36 to ~184K (different depths) |
| Needles at ~243K tokens (`needle_http.py --depths 190000`) | 8/12: case 1 answered 0/4, the reply reasons in the content channel ("raven: 179... wait, need exact") and is cut before the codes | — |

The `--depths 245000` step of `run.sh quality` sends ~313K tokens with `--chars-per-token 4.85` on this tokenizer
(prompts come out ~1.28x the target) and gets HTTP 400 at `-c 262144`; `--depths 190000` gives ~243K. Raw:
[`raw/gsm-nibmain.jsonl`](raw/gsm-nibmain.jsonl), [`raw/needle-nibmain.jsonl`](raw/needle-nibmain.jsonl),
[`raw/needle-nibmain-243k.jsonl`](raw/needle-nibmain-243k.jsonl).

**Conclusion.** nib main `9c32475` + the thinking-cap patch passes the Q1 gates (decode within noise, prefill +2-7%,
GSM8K >= 186) **on the Arch HIP runtime**; on the CachyOS runtime it fails half its starts. Adoption = the new engine
path plus the Arch runtime in the nib launch; needs the user's OK ([queue Q1/Q2](../../docs/ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29)).

## Self-distilled DSpark drafter (archmag3, queue Q6c, 2026-11-29 23:48-00:00)

`raw/queue.sh nibmain nibmain-sd` on an idle host (load < 4, no render): the same nib main build, production flags,
only `--mtp` swapped for archmag3's `mtp.safetensors` (rev `016bfa29`, sha256 `426bfcfa…`, 635,801,416 B).

| Prompt tokens | 7,823 | 33,410 | 137,096 | 258,937 |
|---|---:|---:|---:|---:|
| Decode tok/s, official drafter | 136.6 | 111.0 | 113.3 | 115.3 |
| Decode tok/s, archmag3 | 109.9 | 111.3 | 112.8 | 123.2 |
| Drafter tokens/step, official | 2.16 | 1.77 | 1.88 | 1.89 |
| Drafter tokens/step, archmag3 | 1.85 | 1.69 | 1.78 | 2.06 |
| Prefill tok/s, official / archmag3 | 3,682 / 3,599 | 3,442 / 3,368 | 3,113 / 3,097 | 3,041 / 3,032 |

**Not adopted.** The author's +10.6% tokens/step (NVIDIA, sglang) does not show on nib with the Unbound graft at
temperature 0.6: tokens/step and tok/s move both ways within the two-sample noise, prefill 0.3-2.3% lower. The file stays
under the models folder for a greedy retest if a larger sample is ever wanted.

## Short pass at 32,768 tokens, newest engines (2026-11-30 01:39-02:28)

One depth (33,420 prompt tokens), 256 generated, 2 samples, `depth_http.py` with the round's sampling (temp 0.6,
top_p 0.95, top_k 256, min_p 0) for every arm; idle-gated by `raw/queue-gated.sh`; rows `*-s1130` and `*-s1130r2`
in `raw/speed.jsonl`. Two samples measure drafter acceptance as much as the engine: read tg with the `mtp` column.

| Arm | Engine | File | tg tok/s (samples) | pp tok/s |
|---|---|---|---|---|
| `nibmain` (production) | nib `9c32475` | Unbound v2.1 graft on Nib-Pack NVFP4-Mixed | 115.2 (111.0 / 119.4) | 3,437 |
| `nibmain-base` | nib `9c32475` | Nib-Pack NVFP4-Mixed (base) | 110.9 (111.6 / 110.2) | 3,433 |
| `nib80-base` (run 1) | nib `80d96d0` | same | 87.9 (117.4 / 58.5) | 3,222 |
| `nib80-base` (run 2) | nib `80d96d0` | same | 111.8 (105.5 / 118.0) | 3,413 |
| `nib80-base-ub1k` | nib `80d96d0` `--ubatch 1024` | same | 109.0 (109.1 / 109.0) | **3,599** |
| `pmaya86-on` | Project Maya v1.1.86 | Maya-L NVFP4 + DSpark GGUF, `--drafting on` | 37.8 (72.2 / 3.4) | 112 |
| `pmaya86-best` | Project Maya v1.1.86 | Maya-L NVFP4, `IK2_ATTN_RDNA=1`, `--drafting auto`, `IK2_DRAFT_KV=fp8` | 75.9 (76.1 / 75.7) | 2,971 |
| `tintero-mtp-mayal` | tintero v0.2.1, author's gfx1100 MTP preset | Maya-L NVFP4 + `mtp.safetensors` | 83.0 (83.1 / 83.0) | 2,476 |

- nib stays the fastest engine at 33K. `80d96d0` decodes like `9c32475` (run 1's 58.5 sample did not repeat) and
  `--ubatch 1024` (opt-in, the 5 RDNA3 prefill commits) adds +5% prefill: the best nib build measured.
- Base and Unbound v2.1 graft decode the same on nib (the gap is drafter acceptance).
- Project Maya v1.1.86: `--drafting on` collapsed (second sample 3.4 tok/s, prefill 112 tok/s; cause not
  investigated); the docs' recommended config (`raw/pmaya86-best.json`) runs at 76 tok/s, -32% vs nib.
- tintero: our config equals the author's 262K MTP preset key for key, yet decode stayed flat at 83 tok/s. Source
  reading (2026-11-30): the drafter loads (load failures abort start-up), its log line goes to stdout which
  `serve/server.py` does not keep, and the adaptive controller (`SpecCtl::choose`) falls back to plain decode when
  acceptance is low; the author's 197-227 tok/s are greedy (temperature 0). Next arms `raw/tintero-mtp-ggml.json`
  (`IK2_STATS=1`) and `raw/tintero-mtp-ggml-forced.json` (`IK2_DRAFT_ADAPT=0`) on the author's file (ggml-org
  IQ4_NL, sha256 `cbdf3fa9…`).
- First run of this pass (01:29) measured nothing: `run.sh` was edited while bash executed it and left a server on
  :4444; and `pmaya86-on` first failed on a mis-copied `ik2/tokenizer`. Do not edit `run.sh` while a queue runs.

## Harness bug fixed

`raw/run.sh` built `nibargs` with a newline, and the `bash -c "exec ..."` it feeds ran only the first line: in every
nib arm started before 22:30, the afternoon rows and the three 262K arms included, `--default-temp/top-p/top-k/min-p`,
`--host` and `--port` never reached the server (the `nibmain` `Config` line shows it: `top_p=1.00 top_k=0`). The
measurements stand: `depth_http.py`, `gsm8k_http.py` and `needle_http.py` send the sampling with every request, and
the host/port are nib's own defaults (`127.0.0.1:4444`). Fixed in one line at 22:30 (atomic replace), so the arms
above 262K that follow do apply them; `launch.py`'s production command was never affected (argv list, dry-run checked).

## Conditions

| Item | Value |
|---|---|
| Builds | nib `v0.4.0` (`930d82ba`, `/opt/rocm`, gfx1100); tintero `v0.2.1`; Project Maya `v1.1.85` (`-DMAYA_ENABLE_HIP=ON -DMAYA_PREFILL_MMQ=ON`, ggml from llama.cpp `3cf03257`, ROCm 10 TheRock venv) |
| Files | Maya-L NVFP4 `peasantsmith/Inkling-2-Mini-Maya-GGUF` rev `f5bef914` (sha256 `1945d7b2…` checked), DSpark Q8_0 GGUF (`2ec78510…`), refusal direction; `incoai/Inkling-2-Mini-DFlash2` rev `4f9088ea` |
| Configs | `raw/make_configs.py` writes `raw/pmaya-*.json` (`pmaya-setup` = what `maya.py --setup` writes for one 24 GB AMD card: `--draft <dspark> --drafting auto`, `IK2_KV=fp8`) and `raw/tintero-mtp-*.json` (the v0.2.1 gfx1100 MTP preset with our files) |
| Harness | `raw/run.sh <arm> [speed\|quality]`, `raw/queue.sh <arms...>`, `raw/queue-long.sh` (above 262K); `quality` = GSM8K 192 (nib through `--raw`) + needles at ~32K/128K/245K (`--chars-per-token 4.85`) |

## Resume

Next session (2026-11-30 plan, user stopped after round 2): tintero `tintero-mtp-ggml` and `-forced`; ISTA
GSQ-RCO IQ3_S on nib `80d96d0 --ubatch 1024` (downloaded, sha256 `8a351537…`); Prime v1.1 graft on the Nib-Pack
(`../20261130-prime-nib/`); then GSM8K + needles for the two best; then decide the default (nib `80d96d0` +
`--ubatch 1024` is the engine candidate).

Done: nib at 262K for `nib-prod`, `nibmain` and `nibpr18` (above), and nib PR #18 above 262K, now parked (above).

Still to run on an idle host: `raw/queue.sh pmaya-on pmaya-rdna pmaya-off pmaya-setup` (Q3), `raw/queue.sh
tintero-mtp-mayal tintero-mtp-abiray` (Q4) and `raw/queue.sh nib040 nib040-ub1k nib040-dense` (Q5), then
`raw/start-ab.sh <nib-dir> 10` for the HIP-runtime question (started for `nibmain` at 22:50), then `raw/run.sh <arm>
quality` for the two or three best (Q6). Open: the Unbound v3 decision (Q8, disk plus a converter to nib's layout) is
the user's, and the PR #18 report above waits for the OK to publish. Order and additions:
[plan](../../docs/models/inkling-2-mini.md#next-round-plan-2026-11-29).

## Unbound v3.1 GSQ-RCO (Abiray) on nib 80d96d0 (2026-11-30)

Measured 2026-11-30 14:48-15:06, same harness and flags as the rows above: nib `80d96d0` (= v0.4.1 code
+ the local thinking-cap patch), `--ubatch 1024`, `-c 262144 --kv-type q8_0 --sparse-pages 224`, DSpark, `run.sh`'s
sampling (temperature 0.6 / top_p 0.95 / top_k 256 / min_p 0), `depth_http.py --gen 256 --repeats 2`, one server at a
time on `:4444` (host load at the three starts 2.1 / 8.2 / 3.4, [`raw/conditions.txt`](raw/conditions.txt)). Arms:
`raw/run.sh nib80-v31 | nib80-v31g | nib80-prod`, plus `nibpr18-v31` (the same file on PR #18), which stays parked
with the rest of PR #18.

- **Arm A `nib80-v31`**: Abiray `Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO-IQ3_S.gguf` as published (repo rev
  `f53e7a10`, sha256 `777066c2…`, 11,635,624,096 B). Loads on nib with its IQ3_S experts native and its BF16 dense
  tensors repacked to Q8_0: weights 10.49 GiB, 16.28 GiB total with DSpark at 262K, 7.23 GiB free (VRAM 77%).
- **Arm B `nib80-v31g`**: the Nib-Pack NVFP4-Mixed with the 120 Unbound v3.1 Q8_0 attention tensors read from arm A's
  file (`graft_unbound_q8.py --url <that local file>`; 120 of 120 differed from the pack's): VRAM 97%.
- **Reference `nib80-prod`**: the v2.1 graft file on the same build and flags: VRAM 98%.

| Prompt tokens | 7,823 | 33,420 | 137,725 | 259,328 |
|---|---:|---:|---:|---:|
| Decode tok/s, A (Abiray file as published) | 124.9 | 101.8 | 104.1 | 66.8 (34.2 / 99.5) |
| Decode tok/s, B (v3.1 attention graft) | 134.9 | 114.4 | 116.7 | 112.4 |
| Decode tok/s, reference (v2.1 graft) | 135.0 | 111.8 | 110.1 | 111.8 |
| Drafter tokens/step, A / B / reference | 2.28 / 2.43 / 2.28 | 1.83 / 1.85 / 1.86 | 1.96 / 1.98 / 1.83 | 1.83 / 1.87 / 1.92 |
| Prefill tok/s, A / B / reference | 3,714 / 3,821 / 3,675 | 3,484 / 3,533 / 3,410 | 3,167 / 3,177 / 3,236 | 2,445 / 3,115 / 3,154 |

Raw: [`raw/speed.jsonl`](raw/speed.jsonl) (`nib80-*` rows), [`raw/conditions.txt`](raw/conditions.txt). Two of the 24
samples stopped short of 256 generated tokens (B at 7.8K 159, the reference at 33K 104).

- **B is the fastest of the three from 33K on** and matches the v2.1 graft within the two-sample noise at 7.8K. A's
  tok/s deficit is per step, not drafter acceptance: dividing tg by the mean `mtp` gives 55.5 / 61.7 / 59.0 / 60.2
  for B and 54.8 / 55.6 / 53.2 / 36.5 for A, i.e. A 1% behind at 7.8K, 10% at 33K-138K and 39% at 259K; the IQ3_S
  expert path is what slows down with depth.
- **A's 34.2 tok/s sample at 259K is a decode stall**, the same shape as the `nibpr18-q8-320k` dip above: its
  drafter read 1.78 tokens/step against 1.88 in the 99.5 tok/s sample, and its prefill was the only low one
  (2,445 against 3,115 for B). Host load was 8.2 when the arm ended (2.1 at its start) and another app was using
  the GPU that day, so contention is the candidate; not reproducible on demand.
- **Prefill**: B is within ±4% of the reference at every depth (3,821 / 3,533 / 3,177 / 3,115 against 3,675 /
  3,410 / 3,236 / 3,154); A tracks it to 137K and loses 22% at 259K.
- **A's only gain is VRAM**: 7.23 GiB free at 262K against B's 97% and the reference's 98%. That headroom buys
  context only through PR #18, which is unmerged and unsafe above 262K here (see the GPU reset above).

### What the file is, and what it is not

Abiray's card says Unbound v3/v3.1 changes only the 120 attention tensors. The nokeepai Unbound card describes the
Prime add-on as a LoRA on attention **and** expert layers, and [`raw/diff-v21-v3.txt`](raw/diff-v21-v3.txt) finds v2.1
and v3 differing in the experts and `attn_rel` too (2026-11-29 section above). Both arms therefore carry the v3.1
attention only: a partial v3.1.

### Decision (user, 2026-11-30)

Arm B becomes the default of `inkling2-mini-unbound-nib` / `262k-nib`: file
`Inkling-2-Mini-Unbound-v3.1-attn-NVFP4-Mixed.gguf`, engine nib `80d96d0` with the new profile key `ubatch = 1024`
(the launcher passes `--ubatch`), and sampling `top_p 1.0` per the nokeepai Unbound v3.1 card (temperature 0.6,
top_p 1.0, no `top_k` and no `min_p` stated, thinking cap 4,096 tokens; `top_k 256` stays as the documented nib
deviation). Rollback: the v2.1 graft file plus nib `9c32475`. [`DECISIONS.md`](../../docs/DECISIONS.md) has the row.

### Context: stays 262,144

The nib release sparse cap is 263,680 tokens; above it needs PR #18, which is unmerged and reset the GPU at
`-c 524288` on 2026-11-29. The user set 327,680 as the ceiling for any future test. The 320K arm on A was stopped
before it ran (user call: the GPU was shared with another app). A gains nothing but VRAM headroom over B, so it is
the arm to revisit if PR #18 merges.

### Engine audit (upstream, 2026-11-30)

- nib v0.4.1 head `67290a3` = `80d96d0` + the version bump; PR #18 open; issue #19 open (a `--sparse-meta q4` abort;
  our profiles pass no `--sparse-meta`).
- tintero v0.2.1 (latest release): its expert kernels take no IQ3_S
  ([compatibility](../../docs/models/inkling-2-mini.md#engine-x-quant-compatibility-2026-11-30)), so it cannot load
  this file.
- Project Maya v1.1.86 latest; Strata v0.2.23 latest (58 / 44 / 25 / 18 tok/s on the ISTA GSQ-RCO IQ3_S).
- llama.cpp b12864 has `inkling2_loop` and DSpark (PR #32218 merged 2026-11-24); not measured here.

Quick quality on the launched default (`ia`, 2026-11-30 15:09, GSM8K 48 `--raw`, needles 2 cases x 4 at ~32K/~128K): GSM8K 48/48 (0 truncated), needles 16/16; device VRAM 22.92 / 23.98 GiB with vision (raw `gsm-default-v31g.jsonl`, `needle-default-v31g.jsonl`).
