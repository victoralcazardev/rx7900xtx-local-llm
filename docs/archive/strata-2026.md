# Strata and Qwen3.8-Flash-Next history (2026)

Frozen record of the Strata engine and the Qwen3.8-Flash-Next sets tried on it, from the 2026-09-29 desk review
to the 2026-11-23 NVMe rule. Strata left this setup on 2026-12-09: nothing here beat the 15 tok/s floor except the
ISTA IQ2_XS set (59-65 tok/s warm short), which failed the coding suite ([`STATUS.md`](../STATUS.md)). This file
now holds everything the three live docs carried (`docs/models/strata-qwen-flash-next.md`,
`docs/models/strata-tuning-gfx1100.md`, `docs/sop/strata.md`), which keep pointer stubs so their links resolve;
the last three merged blocks below come from that retirement. `scripts/strata.py` and
`bench/strata_longctx_quality.py` were deleted with the engine. Frozen: verbatim from the original except relative
links that had to move with the file. The two superseded state blocks come first, as in the original.

## Current state (2026-10-30)

Superseded: see [Current state (2026-11-05)](#current-state-2026-11-05); the 2026-10-30 install is in
[IQ2_XS on v0.2.8](#iq2_xs-on-v028-2026-10-30).

The sections below are dated history, oldest first: a desk review (2026-09-29 to 2026-10-08), the first run
(2026-10-15), the tuning plan (2026-10-16), the 2026-10-24 review, the 2026-10-30 config review and fit check,
the IQ2_XS runs (2026-10-30/31) and the 2026-11-05 Unsloth trial.

## Parked state (2026-10-21, ended 2026-10-24)

Decision 2026-10-21 (commit `475405c`): park Gyro-S/Strata testing until new models arrive. Coder shard 1
was deleted on 2026-10-19 (upstream replaced it; shard 2 kept), so the Coder is not installed. Last
measured config and numbers: the sections below (262K, KV int8, 3 GiB VRAM reserve, 52-57 tok/s, retrieval
20/20 to 240K). Version drift: upstream Strata is at v0.2.3 (2026-10-23, engine 0.1.48; ships a
`linux-x86_64-hip-rx7900` package the author has not run on real RX 7000 hardware); the last local
build was v0.2.0-beta-4. Nothing was tested on v0.2.x.

## Review 2026-10-06: v0.1.40 and the xyzzing gfx1100 fork

Desk review again, nothing measured here. Triggered by a community post for
[xyzzing/Strata v0.1.39-rocm.1](https://github.com/xyzzing/Strata/releases/tag/v0.1.39-rocm.1)
("+22.8% prefill WMMA arm, hipBLASLt table ... decode rates of above 100 t/s").

**The fork.** [xyzzing/Strata](https://github.com/xyzzing/Strata) is a GitHub fork of
Niko1221/Strata (MIT) that keeps a gfx1100 HIP line after upstream moved its HIP lead to RDNA4
(gfx1201). Its [`GFX1100.md`](https://github.com/xyzzing/Strata/blob/main/GFX1100.md) states the
work is produced by an AI engineering agent (GLM-5.3) under xyzzing's direction; the test machine
is an RX 7900 XTX, Ryzen 9 7900X, 96 GB RAM, ROCm 7.1.1 / 10.2 nightly, no power cap stated. The
release binary is "compile-validated in CI ... nothing here executed a model". Upstream merges
contributions by hand: fork PRs #755 and #786 were closed unmerged on 2026-10-06, and their
content shipped in upstream
[v0.1.40](https://github.com/Niko1221/Strata/releases/tag/v0.1.40) (gfx1100 hipBLASLt table for
100500; RDNA3 WMMA prompt attention behind `STRATA_HIP_WMMA=1`). A trial here would use upstream
v0.1.40, not the fork.

| Claim | Upstream evidence | Status |
|---|---|---|
| Decode above 100 tok/s on an RX 7900 XTX | Not found in the fork's docs, its releases or upstream docs. Highest primary figure: 88.4 tok/s ([PR #745](https://github.com/Niko1221/Strata/pull/745): warm, same ~61-token request repeated, 200 greedy tokens, 65K context, int8 KV, MTP, 96 GB RAM). Steady decode in `GFX1100.md`: 56.8-64.2 tok/s from 1K to 128K (greedy, 256 tokens, IQ3_S). The "~100 tok/s" in the v0.1.20-rocm.4 notes is prompt reading at ~500-token prompts | Not found; best primary figure 88.4 tok/s under narrow conditions |
| +22.8% prefill from the WMMA arm | [PR #786](https://github.com/Niko1221/Strata/pull/786): 128K, 5/5 pairs, 1,513.8 to 1,863.2 tok/s. Replaces an FP32 prompt-attention fallback without matrix cores; attention share of prefill drops from ~27% to ~10% | Verified (source read), 128K only |
| +82% prefill from the hipBLASLt table | Baseline was a ROCm nightly falling back to plain hipBLAS (926 tok/s); against the table-less ROCm 7.1.1 baseline (1,403 tok/s) the gain is ~+20% | Confounded baseline |

**Fit on this machine: unchanged.** The fork's numbers come from 96 GB RAM. Upstream's
`docs/AMD_HIP_PERFORMANCE.md` describes an 8 GiB RAM headroom guard for `--resident-cpu-experts`
on AMD, stricter than the 4 GiB above; with 31.25 GiB usable and ~10 GiB of desktop use this
makes the resident Coder IQ1_M plan tighter (reading, not tested). `GFX1100.md` also reports MTP
acceptance collapsing from 0.803 to 0.056 at 512K depth. The trial criterion and plan B above
stand.

**What transfers to the dense 27B on llama.cpp b11371: nothing directly.**

- hipBLASLt table: not loadable by llama.cpp (Strata's own format). In b11371,
  `ggml_cuda_should_use_mmq` (`ggml/src/ggml-cuda/mmq.cu`) sends every IQ type and Q4_K to MMQ on
  RDNA3 at any batch size; only Q2_K, IQ2_XS/IQ2_S and Q6_K use dequantize plus hipBLAS above 128
  tokens. In `Qwen3.8-27B-GSQ-RCO-IQ3_S-mtp` that is ~0.75 GiB (Q2_K 0.22, Q6_K 0.32, IQ2_XS
  0.21), about 6% of weight bytes. `ROCBLAS_USE_HIPBLASLT=1` was already noise at empty context
  ([engines.md](../measurements/engines.md)).
- WMMA prompt attention: llama.cpp already selects its MMA (WMMA) FlashAttention kernel for large
  batches on RDNA3 (`ggml/src/ggml-cuda/fattn.cu`). Strata's gain came from replacing a fallback
  llama.cpp does not have.
- k8v4 with Hadamard rotation: llama.cpp already rotates quantized K/V; V at 4 bit already lost on
  KLD ([TRIED.md](../TRIED.md)).
- `--spec-min-p 0.70`: the llama.cpp equivalent `--spec-draft-p-min` already lost
  ([TRIED.md](../TRIED.md)). `--spec 3` matches the adopted MTP n=3.
- The transferable lesson is the method: PR #786 found the gain by measuring the attention share
  of prefill time at depth. The same split has not been measured for this profile at 240K, where
  prefill runs at 380 tok/s.

## Review 2026-10-08: releases, AMD notes, and RAM budget

Desk review of upstream releases plus a local `/proc/meminfo` read. Nothing run on this machine.

**Upstream releases (Niko1221/Strata).** v0.1.40.1 (2026-10-06) narrows the tool-call rescue from
thinking; Python only. v0.1.40.2 adds Intel Arc and multi-GPU gains; its default answers are
byte-identical to v0.1.40. v0.1.40.3 fixes Intel and Windows AMD. v0.1.40.4 fixes Pascal decode.
v0.1.41 (2026-10-08, latest) targets multi-GPU, NVIDIA short prompts and Windows with low RAM. Its
release tables show no gfx1100 decode change; the one Radeon row is an R9700 with decode "equal".
Two defaults change in v0.1.41: `--batch` on a layer split runs one group per GPU, and short prompt
chunks on one NVIDIA GPU use the CPU for some experts, which changes the last bits of the output.

**AMD notes (`docs/AMD_HIP.md`, v0.1.41).** With `--resident-experts`, the start log prints how many
of the prompt path's lendable slots keep their experts in RAM (`N of M`). Uncovered experts are read
from the pack during the prompt. Reporter on an RX 7900 XTX (gfx1100, v0.1.40.2, 50 GB RAM), 74K
prompt: 2,583 tok/s with 6201 of 6201 covered; 1,810 tok/s with 5093 of 6202. The "925 to 2,503
tok/s" chain (`--resident-experts` is the 1,092 to 2,503 step) is the reporter's and is not re-measured
upstream. Status: hypothesis here.

**Fork (xyzzing/Strata).** Latest release is still v0.1.39-rocm.1 (2026-10-06); main has commits up
to 2026-10-07. `compare` against upstream v0.1.40 finds no common ancestor, so the fork is not rebased
and upstream fixes have to be ported by hand.

**RAM budget (corrected later on 2026-10-08).** Strata sizes the resident set from `MemAvailable` at
engine start minus `STRATA_RESIDENT_HEADROOM_GIB` (default 4 GiB; setup's tip is 6 GiB on PCs with 48 GB
of RAM or less): upstream `docs/AMD_HIP.md` (v0.1.41) and `setup.py` (`bench_tips`). A first draft of this
section used `MemTotal - AnonPages - Shmem` (16.0 GiB budget), which overstates it: `MemAvailable` also
excludes kernel memory and reserves. Measured 2026-10-08, desktop open, no `llama-server` running:

- `MemAvailable` 19,879,752 kB (18.96 GiB); `AnonPages` + `Shmem` 9.63 GiB, a 2.66 GiB gap to
  `MemTotal - MemAvailable`.
- Budget for experts in RAM: **14.96 GiB** at 4 GiB headroom, **12.96 GiB** at 6 GiB. It moves with
  whatever else runs (QtWebEngine alone was 3.2 GiB RSS at one check), so read it right before a start.

**RAM needed (upstream setup heuristic; computed, not measured).** The RAM copy holds the experts the GPU
cache does not. `setup.py` estimates the GPU share as VRAM - 5 GB (dense weights, buffers, 32K of KV) minus
the KV beyond 32K (13 layers x 1,056 B per token at int8; in the low-RAM mode the KV stays in VRAM). The
base is the pack's expert arena (`MODELS` in `setup.py`), not shard 1, which also holds non-expert weights;
the first draft's 18.2 GiB subtracted the GPU share from shard 1.

| Quant | Expert arena (setup, GB) | RAM need at 32K | at 128K | at 262K |
|---|---:|---:|---:|---:|
| Q2_0 | 34.0 | 14.0 GiB | 15.2 GiB | 16.9 GiB |
| IQ2_XS | 35.5 | 15.4 GiB | 16.6 GiB | 18.3 GiB |
| IQ3_XXS | 42.9 | 22.3 GiB | 23.5 GiB | 25.2 GiB |
| Coder IQ1_M | 23.4 | 4.1 GiB | 5.4 GiB | 7.0 GiB |

The table assumes Strata gets the whole 24 GB card. The desktop held 1.54 GiB of VRAM at the check and
upstream recommends `--vram-reserve-mib 3072` on a Linux desktop, which moves roughly 1.5-3 GB more into
RAM (hypothesis). Setup's own check (`ram >= rest + 10`) picks the resident variant for Q2_0 and IQ2_XS even
at 262K; the engine then falls back to the mapped mode at start when the budget is short, so only the start
log settles it.

Reading against the budget: Q2_0 fits at 32K only with 4 GiB headroom and not at 128K or deeper with the
desktop open; IQ2_XS is worse; IQ3_XXS never fits; the Coder fits at every depth with at least 5.9 GiB of
margin. This replaces the 2026-09-30 figure of "~12 GB of experts in RAM" for the Coder (taken from shard 1)
and its IQ2_XS exclusion reasoning (the conclusion for IQ2_XS stands).

**Host limits not covered by upstream's data.**

- **CPU**: Ryzen 7 5700X (Zen 3, AVX2, no AVX-512; AM4, so DDR4). Every upstream gfx1100 figure comes from
  Zen 4 AVX-512 hosts with 50-96 GB of RAM (Ryzen 9 7900X, 7950X3D). The CPU computes the experts missing
  from VRAM, so decode here can stay below upstream's 59-65 tok/s even when the model fits (hypothesis).
- **Pageable copy**: on ROCm setup writes `STRATA_RESIDENT_PIN=0` (`setup.py`), so the copy is ordinary
  anonymous memory. This machine has a 31.3 GiB zram swap at swappiness 150 (measured): under pressure the
  kernel can move resident experts to zram, which the `resident RAM: ... blob reads from the file` line does
  not count. `docs/AMD_HIP.md` also reports GPU queue stalls while the kernel reclaims host pages pinned
  through KFD userptr (one-machine reports, cause not confirmed).
- **PLE**: the n-gram table is read with `--ple-io direct` (the default, unbuffered past the OS cache,
  `docs/DETAILS.md`). It does not compete for page cache, but it reads the SSD every token by design, so
  "0 SSD reads" means 0 expert blob reads plus 0 swap-in, not zero disk I/O.
- **Quality bench**: `bench/longctx_quality.py` launches `llama-server` and uses `/tokenize`, `/completion`
  and `timings`. Strata's server exposes none of them (`/v1/chat/completions`, `/v1/messages`,
  `/v1/responses`), so a quality pass on Strata needs an adapter first.

**Trial plan (proposal, not adopted).** The comparison that matters is depth: Strata's decode is nearly flat
in context, while the 27B runs 25.9 / 45.9 / 19.3 tok/s (essay/copy/code) at 240K
([`STATUS.md`](../STATUS.md)). Model: the Coder IQ1_M, the only quant whose resident variant fits with
margin, so the trial measures the resident path and not the mapped fallback. Each step stops the trial on
failure:

1. Read `MemAvailable` and VRAM use with desktop applications closed (no download).
2. Strata v0.1.41 with the Coder: the start log shows the resident variant, `N of M` lendable slots with
   N = M, 0 blob reads per request; `pswpin` in `/proc/vmstat` does not move; no `verify: timed out`.
3. Decode on real coding requests at 4K, 128K and 240K, temperature 0: more than 60 tok/s at 4K, more than
   45 tok/s at 128K and deeper, and above the 27B's 19.3 tok/s code row at 240K.
4. Quality: adapt `bench/longctx_quality.py` to Strata's API and match the 27B's results.

## First run 2026-10-15: v0.1.44.1, Coder IQ1_M

Installed on request as a usable alternative to the 27B (procedure: [`../sop/strata.md`](../sop/strata.md)).
Evidence: [`results/20261015-strata-coder-first-run/`](../../results/20261015-strata-coder-first-run/README.md).

- **128K + KV int8 works**: short coding requests 67-78 tok/s, a ~95K-token prompt read at 844 tok/s and then
  66.7 tok/s of generation (2026-10-08 plan items 2-3: speed bar at 128K passed; 240K not reachable, see below).
- **262K + int8 fails** on 31 GiB: short requests drop to 28-41 tok/s and a ~100K prompt stalled 60 s at
  prefill (3.3 GiB in swap) until the engine restarted.
- **k8v4 is worse here, not better**: it frees KV VRAM, the GPU caches fewer experts, the RAM copy grows from
  7.75 to 10.45 GiB, and a deep prompt triggered the kernel OOM killer (desktop killed).
- RAM, not VRAM, is the limit on this machine: 13-14 GiB were available with the desktop and agent CLIs
  open. The 2026-10-08 plan's step 1 (measure with applications closed) was skipped and is what bit us.

### Next iteration (goal: the longest context that keeps quality)

1. Free RAM first (close browser/Electron apps/idle CLIs, empty `/tmp`, which is a tmpfs; `MemAvailable` ≥ 16
   GiB, ideally 20+), then re-run 128K int8 with a ~120K prompt; confirm no `stall report`, swap flat. The
   2026-10-15 restart OOM'd while idle ([`results/20261015-strata-coder-idle-oom/`](../../results/20261015-strata-coder-idle-oom/README.md)):
   the headroom sizes the copy from free RAM, so fix it with `--resident-budget-gib N` and log `GPUActive`.
   **Done 2026-10-15** ([`results/20261015-strata-coder-context-steps/`](../../results/20261015-strata-coder-context-steps/README.md)):
   128K, 200K and 262K int8 all pass the speed bar (63.4 tok/s at 257K fill, no stall, ≥9.7 GiB free); the
   first run's 262K stall is superseded (8 GiB of tmpfs files were in RAM). Retrieval (step 4's adapter,
   `bench/strata_longctx_quality.py`) 20/20 at 128K and 190K, like the 27B; 240K 4/4 when opening Slack
   crashed the desktop: with ~600 MiB VRAM free the driver pushed 10-15 GiB of GPU memory into RAM.
   Next: `./setup.sh --vram-reserve-mib 3072`, re-measure speed, finish the 240K row (documents 2-5).
   **Done 2026-10-16** ([`results/20261016-strata-coder-vram-reserve/`](../../results/20261016-strata-coder-vram-reserve/README.md)):
   ~1.4 GiB of VRAM stays free (0.6 GiB at the prefill peak) and a Slack launch costs 0.11 GiB with no
   eviction to RAM; gen 52.2-56.6 tok/s (single runs, -3% to -13%); 240K retrieval 20/20. The cost is a
   15.03 GiB RAM copy (was 12.71), so start with `MemAvailable` ≥ 21 GiB. This is the recommended Strata
   config: 262K, KV int8 (no 4-bit KV), 3 GiB VRAM reserve.
2. Step context up with RAM free: 200K (`--context 204800`, inside the trained 262K) int8, then 262K int8.
   Pass = no stall, `pswpin` flat, decode > 45 tok/s at 128K+ fill. Record `experts in RAM` and VRAM free.
3. Only if RAM allows: `--kv-streaming on` (upstream: ~1.8 GiB RAM at 128K, ~3.6 GiB at 262K) keeps the KV off
   the GPU so more experts fit in VRAM; measure it against step 2.
4. Quality gate before any wider use: adapt `bench/longctx_quality.py` to Strata's API (it is OpenAI-compatible)
   and compare with the 27B at the same depths; temperature 0, reasoning off.
5. Not tried yet: a hipBLASLt tuning table (system ROCm 7.2.4 ships no hipBLASLt; setup's TheRock wheels path
   would bring one, ~10 GB) for faster prefill. `--adapt-async 1` moved to the tuning plan below.

### Tuning plan 2026-10-16 (not run)

Config-only: flags, env vars and the run config JSON; Strata's source stays untouched so official updates apply
cleanly. Base: the 2026-10-16 config (262K, KV int8, `--vram-reserve-mib 3072`). One variable per phase; each
phase starts from the previous phase's adopted config. A candidate that misses its bar goes to
[`TRIED.md`](../TRIED.md). Paths: `<S>` = the Strata clone (`~/IA/Motores/Strata`), `<D>` = `~/IA/Motores/Strata-data`,
`<cfg>` = `<S>/strata-coder-iq1_m.json`.

**F0: refresh before running (every time this plan is picked up).** The plan outlives Strata releases, models
and quants. Before P0: `python3 scripts/strata.py status`; if upstream is ahead, `python3 scripts/strata.py
update` and record the new `describe`. Then re-check every flag and env var used below against that version's
`docs/DETAILS.md` (and `engine/strata --help`): drop a phase whose option was removed or became the default, and
note renamed ones here. If a new Qwen model or quant is the reason for picking this up, run it through
[`../sop/new-model.md`](../sop/new-model.md) (plan step C1) first; this plan then applies only if Strata stays in
use, re-based on that model's config.

**P0: preconditions (every phase).**

1. Record `git -C <S> describe --tags` and do not run `./update.sh` or `./setup.sh` until the plan ends: the bench
   filler is `<S>/src`, so an update changes the prompts, and setup can rewrite `<cfg>` args (see the SOP gotcha).
2. `cp <cfg> <cfg>.pre-<phase>` before each edit; rollback = copy it back and `qwen-flash stop && qwen-flash start`.
3. Same desktop state for every run: browser and Electron apps closed, `/tmp` under 2 GiB, `MemAvailable` ≥ 21 GiB
   (`qwen-flash start` refuses otherwise; never pass `--force` during the plan).
4. Keep each phase's tooling in its result folder, `results/<date>-strata-<phase>/`: copy
   `results/20261015-strata-coder-context-steps/strata_bench.py` there and add a RAM watcher script there (2 s
   samples: `MemAvailable`, `GPUActive`, GTT, VRAM used, zram, swap used, `pswpin`; GTT is
   `mem_info_gtt_used`, not `GPUReclaim`). Both are part of the evidence.

**F1: vendor sampling (quality, ~15 min).** Without a `sampling` block the server answers requests that send no
temperature greedily (Strata `serve/server.py:743-744`, `serve/runconfig.py:20-21`); the harness entry in the
omp `models.yml` sets none. The [Qwen3.8-Flash-Next card](https://huggingface.co/Qwen/Qwen3.8-Flash-Next) gives for
thinking mode `temperature=1.0, top_p=0.95, top_k=20, min_p=0.0, presence_penalty=0.0,
repetition_penalty=1.0`; its SWE results use temperature 1.0.

1. Add to `<cfg>`: `"sampling": {"temperature": 1.0, "top_p": 0.95, "top_k": 20, "min_p": 0.0}` (the penalties
   are the card's values already; `top_k` must be 1-64). Validate with `python3 -m json.tool <cfg>`.
2. Restart. Done when the server log shows `[strata] sampling defaults from the config: ...` with these four values.
3. Send the same prompt twice with no `temperature` field: the two answers differ (greedy would repeat them).
   Send it once with `"temperature": 0`: two such answers are identical (explicit values still win).
4. One short harness session on `local-flash-262k` ends with `finish_reason: stop` and no repetition loop.
5. Docs: install section of [`../sop/strata.md`](../sop/strata.md) (the block next to the headroom env), one
   `DECISIONS.md` row, `CHANGELOG.md`. Rollback: remove the block.

Whether omp sends its own temperature is unverified (the server log does not print request sampling); the block
is harmless either way, because a request's own values win.

**F2: adaptive expert swaps, interleaved A/B/C (speed, ~75 min).**

| Arm | Change in `<cfg>` | Bit-exact run to run |
|---|---|---|
| A | none (F1 config) | yes |
| B | `"--adapt-async", "1"` appended to `args` | no (`--help`) |
| C | `"STRATA_ADAPT_OVERLAP_RESIDENT": "1"` in `env` | yes; upstream comment: RTX A4000 +7.0%, RTX 3060 -2.6% where CPU experts and copies share RAM bandwidth (`src/program/generate.cpp:8746-8747`) |

1. Edit the phase copy of `strata_bench.py`: request `"temperature": 0` (instead of 0.6) so every arm decodes the
   same text and MTP acceptance is comparable, and print a SHA-256 of `content + reasoning_content` per request.
2. Order A B C, three times; a fresh `qwen-flash start` per run; `STRATA_DIR=<S> python3 strata_bench.py 120000
   250000` with the watcher running. Save each run's output, its engine start lines and the `expert tiers:` lines.
3. Checks per run: the start log for C says the adaptive overlap is on (A says
   `not in the resident RAM mode unless STRATA_ADAPT_OVERLAP_RESIDENT=1`); B and C exclude each other
   (`generate.cpp:8741`), so never set both; no `stall report`; `files 0 blobs`.
4. A and C must give the same SHA per request. A difference means C is not exact here: record it and judge C
   by B's rule.
5. Adopt an arm only if its median gen tok/s beats A by ≥ 5% at both ~120K and ~250K, it wins at least 2 of the 3
   A/arm pairs at each depth, there is no stall, and min `MemAvailable` stays > 5 GiB. B also needs 8/8 in
   `cd bench && python3 strata_longctx_quality.py --depths 190000 --docs 2`. If B and C both pass, take C.
6. Docs: result folder + `results/INDEX.md` row, outcome here, `DECISIONS.md` or `TRIED.md` row, SOP if adopted.

**F3: learned expert profile (cold-start speed, ~40 min, needs a real session).** Shipped profile:
`<S>/data/expert-profile-coder.bin` (the `--expert-profile` value in `<cfg>`).

1. Baseline: two fresh starts on the F2 config; on each, record short #1 and ~120K (phase bench, temperature 0)
   and the `expert tiers: GPU <N> hits` lines.
2. Add `"--expert-profile-save", "<D>/profile-coder-learned.bin"` to `args`; run at least 20 min of real
   harness coding work (the user's session). Do not train on `strata_bench.py`: it is the measurement workload,
   so the result would be circular. No real session = skip F3 and say so.
3. `qwen-flash stop` (the profile is written on quit); check the file exists and is non-empty.
4. Point `--expert-profile` at the learned file, remove `--expert-profile-save`, repeat step 1 twice.
5. Adopt if the first request is ≥ 5% faster at ~120K or the GPU hits per request rise, with no growth of the
   `experts in RAM` start line. Keep the shipped profile; after any Strata update, go back to it and re-learn
   (the pack or profile format can change). Risk: the profile is biased toward the traffic it learned from.

**F4: community-config candidates (speed, after F2; from the
[2026-10-30 review](#review-2026-10-30-a-community-windows-iq3_xxs-run-config)).** One arm per row, each an
interleaved A/arm pair on the adopted config with F2's bench, temperature 0, SHA per request:

| Arm | Change | Adopt if |
|---|---|---|
| F4a | `--spec-min-p 0.70` in `user_args` (now 0.5) | F2's speed rule (≥ 5% at ~120K and ~250K, 2 of 3 pairs, no stall); a draft-acceptance option, so text must match A or pass 8/8 retrieval at 190K |
| F4b | `--prefill auto:16384` in `user_args` (now `auto`) | **Done, rejected (2026-10-30, IQ2_XS):** explicit `--prefill 16384` read 120K at 331 vs. 552-672 tok/s, and `auto:32768` was cut to 4096-token chunks by the host-aware plan ([TRIED.md](../TRIED.md), [results](../../results/20261030-strata-iq2xs-baseline/README.md)); a bigger chunk lends more GPU slots whose experts then stream from `experts.bin`. Do not reopen from the engine's "fewest passes win" log line |
| F4c | `STRATA_GDN_CHUNKED=1` in `env` | F4b's rule plus retrieval, since it changes rounding (upstream measured +1.5-2% prompt on gfx1151 only, `AMD_HIP.md`). Dropped 2026-10-31: `STRATA_PREFILL_MMQ` (already on: built with `STRATA_PREFILL_MMQ=ON` and on when unset, `prefill.cpp:1352`), `STRATA_SPLIT_OVERLAP` (stages on different GPUs only, `MULTI_GPU.md`), `STRATA_PF_FUSED` (gfx12 native IQ packs, `AMD_HIP.md`; rejected at parity on gfx1100 by the xyzzing fork) |
| F4d | `STRATA_RAM_ADAPT=1` in `env` with `--adapt-every`, resident mode only | F2's speed rule plus a lower `blob reads from the file` count. Inert in mapped mode (needs the RAM copy; [quality gates](#quality-gates-2026-10-3031), source-checked), so it waits for a resident-mode config; upstream numbers are CUDA (RTX 3060), HIP support unverified |

Adopted values go to `models.toml` `[strata.coder-iq1_m]` and `scripts/strata.py apply`; losers to
[`TRIED.md`](../TRIED.md). Then the coding suite once on the final config (plan step C2's gate).

**Out of scope, with reason:** `--conversation-cache-mib` (costs RAM, the binding limit here); the hipBLASLt
table (needs another ROCm install, ~10 GB); `--kv-grow` (needs every expert in RAM, not the resident mode);
`STRATA_HIP_WMMA` (RDNA4 only); `--vram-reserve-later-mib` (layer-split later cards only).

## Review 2026-10-24: v0.2.4.2, the 2026-10-19 Coder and the 27B

Desk review; nothing measured yet on v0.2.4.2. Strata clone updated with `./update.sh` from v0.2.0-beta-4 to
`v0.2.4.2-6-g7dd5cf18`; Gyro-S data (81 GB) deleted at the user's choice.

**The Coder changed upstream.** ISTA-DASLab replaced shard 1 on 2026-10-19 (commits `d1d94679`, `6e7d7948`,
`bba88856`; shard 2 unchanged, sha256 `316b46f3…`). New shard 1: 29,608,446,496 bytes, LFS sha256 `bfa3644d…`.
Card: "looping is reduced and coding performance is higher, with SWE-bench Verified rising from 75.60 to
79.20 and LiveCodeBench v6 from 86.28 to 87.43" (source-checked, card text; not reproduced here).

**Setup v0.2.4.2 still pins the old shard 1** (source-checked, `setup.py` at `v0.2.4.2`): `HF_REVISIONS` pins the
Coder repo to `5348543e` (2026-09-29) and `CODER_FILES` to sha256 `e11083ba…`; the re-pin is upstream
[PR #3445](https://github.com/Niko1221/Strata/pull/3445) (open). A download gets the old shard. Files given with
`--gguf-dir` only get a whole-file check against their own tensor directory (finish mark `whole (checked against
its own tensor directory)`), so the new shard installs with an unmodified `setup.py`: verified 2026-10-24, setup
run twice (once with PR #3445 applied, once without), exit 0 both times, the mark never held the pinned SHA-256.
The new shard's SHA-256 was checked by hand against the HF LFS hash.

**The shipped expert profile is stale for the new shard** (upstream
[#3448](https://github.com/Niko1221/Strata/issues/3448), open; reporter-measured on an RTX 4070): the re-indexed
experts leave 2 of 12,288 profile pairs pointing at the same expert. The profile is only a tie-breaker after the
learned heat, and a rebuilt profile measured the same (43.6 vs. 44.8 tok/s, inside ±5%). Hypothesis here; the
tuning plan's F3 (learned profile) covers it.

**Run config keeps hand-set options** (source-checked, `strata_control/user_args.py`): `"user_args"` in
`strata-<model>.json` is re-applied on top of setup's generated `"args"` by every setup run and start, so
settings no longer get lost on `./update.sh` (the 2026-10-16 SOP gotcha). `serve/runconfig.py` also accepts a
`"sampling"` block (temperature, top_p, top_k 1-64, min_p) used for requests that send none.

**Coder vs. the 27B (vendor numbers, not measured here).** Qwen's
[Flash-Next card](https://huggingface.co/Qwen/Qwen3.8-Flash-Next) compares the full model with the 27B:

| Benchmark | Flash-Next (full) | Qwen3.8-27B |
|---|---|---|
| SWE-bench Pro | 62.5 | 61.7 |
| DeepSWE 1.1 | 58.7 | 42.2 |
| SWE-bench Multilingual | 81.0 | 73.8 |
| NL2Repo-Bench | 48.1 | 42.3 |
| LiveCodeBench v6 | 91.9 | 90.3 |
| GPQA Diamond | 91.7 | 89.2 |

The Coder keeps 256 of 512 experts, chosen on code data; ISTA reports 95.7% of BF16 on SWE-bench Verified
(79.20 vs. 82.80) and 100% on LiveCodeBench v6, at xhigh effort. Its BF16 LiveCodeBench (87.43) differs from
Qwen's 91.9, so the two tables use different setups and do not combine exactly. Applying 95.7% to SWE-bench Pro
gives ~60, level with the 27B (inference, not a measurement). Upstream Strata and ISTA both say the Coder is
weaker outside code and in languages other than English.

Speed is the measured difference (older engine and shard: [first run](#first-run-2026-10-15-v01441-coder-iq1_m)):
52-57 tok/s at every depth to 262K vs. the 27B's 22.5-33.2 at 240K; at empty context both are ~70-78 tok/s.
Coding quality on this machine is open until the coding suite runs on both (plan step B2).


**Installed 2026-10-24** (procedure: [`../sop/strata.md`](../sop/strata.md); settings: `[strata.coder-iq1_m]` in
`models.toml`). Setup recompiled the engine for gfx1100 and built the pack from the new shard (`experts.bin`
23.42 GiB). First start: ready in 33-39 s, `resident RAM mode: 15.06 GiB of experts in RAM`, expert cache 6,184
slots (11.76 GiB of VRAM), 3,014 MiB of VRAM free with everything loaded, adaptive overlap off (the default in
the resident mode). Smoke: two short coding requests ended `finish_reason: stop`; without a request temperature
they gave different text, so the tracked `sampling` block is in use. Speed, retrieval and the coding suite were
**not** measured on this version: the tuning plan's F2 A/B/C was stopped in its first run (user needed the GPU),
no numbers. Next: F2, then 240K retrieval, then the coding suite (plan step B2).

## Review 2026-10-30: a community Windows IQ3_XXS run config

Desk review of a Strata run config (Windows, IQ3_XXS, 1 GPU, 256K) a user shared, against this setup; nothing
run. Local clone `v0.2.4.2-6-g7dd5cf18`, upstream `v0.2.8` (727 commits ahead, `scripts/strata.py status`).
Every flag and `STRATA_*` variable in it exists in both versions (`git grep`, code outside `*.md`); whether their
meaning changed between the two was not checked.

**Not transferable:**

- **IQ3_XXS with `--mmap-experts --resident-budget-gib 22`**: upstream `DETAILS.md` says IQ3_XXS stays mapped
  on 32 GB, and the budget leaves 4 GiB of headroom on top; 31.25 GiB usable here (see the RAM-budget review).
- **`--kv k8v4`, `--vram-reserve-mib 1400`**: both already lost here (2026-10-15 OOM kill; 2026-10-16 reserve
  3072 after a Slack launch ended the KDE session; [`DECISIONS.md`](../DECISIONS.md)).
- **`--control-vector-scaled ...experimental-speed-projection.gguf:1.0`** (layers 4-44, `--cvec-mode project`):
  not a speed option. Upstream's own result (`bench/results/2026-09-27-esp/README.md`, source-checked) calls it
  a refusal-direction projection; on the same tokens it is 0.2-0.4% slower, code perplexity 2.594 -> 2.982,
  same top-1 92.8% on code. Its faster served tok/s came from different (more copied) text. Rejected for coding.
- **`--vision` with an elastic encoder**: per `DETAILS.md` the elastic encoder turns `--kv-grow` off, so the
  config contradicts itself; vision is unused here.
- **`HIP_PATH`/`ROCM_PATH` probe paths, `lib_dirs`, a Windows `STRATA_HIPBLASLT_TUNING` file**: Windows-only.
- **`--kv-grow`, `STRATA_HIP_WMMA`, the hipBLASLt table**: already out of scope in the
  [tuning plan](#tuning-plan-2026-10-16-not-run).

**Candidates, queued as the tuning plan's F4** (after F2): `--spec-min-p 0.70` (here 0.5), `--prefill
auto:16384` (here `auto`), and the env switches `STRATA_PF_FUSED`, `STRATA_PREFILL_MMQ`, `STRATA_GDN_CHUNKED`,
`STRATA_SPLIT_OVERLAP` (unverified whether Linux setup already sets them by default). `--adapt-async 1` is
already F2's arm B. Status: open.

## Fit check 2026-10-30: IQ2_XS and IQ3_XXS without SSD reads

Question: can either full-expert size keep every expert in VRAM or RAM, so no expert is read from the SSD (the
shard-2 lookup table is always read from the SSD, a few rows per token)? Arithmetic only, nothing run.

**Measured inputs** (Coder start log, 2026-10-24, 262K, KV int8, `--vram-reserve-mib 3072`): `23.4 GiB experts,
11.8 GiB in the GPU caches, 15.1 GiB RAM copy (1793 lend slots kept), file tier 0.0 GiB`; the prompt path borrows
1793 GPU slots (3.40 GiB), whose experts must also sit in RAM, so RAM copy = experts - GPU cache + lend
(23.42 - 11.76 + 3.40 = 15.06, matches). Memory guard at start with a cleaned desktop: 6.9 GiB in use,
`MemAvailable` 24.3 GiB; Strata keeps `STRATA_RESIDENT_HEADROOM_GIB` free (default 4, here 6).

**Expert sizes**: upstream `MODELS.md` "Experts in shard 1" (IQ2_XS 35.5, IQ3_XXS 43, Coder 23) as the upper
bound; shard 1 size minus the Coder's non-expert part (27.58 - 23.42 = 4.16 GiB) as the lower bound (HF sizes:
IQ2_XS 39.23 GB, IQ3_XXS 47.04 GB). Assumes the same VRAM budget for the expert cache as the Coder.

| Size | Experts (GiB) | RAM copy for zero file reads (GiB) | RAM copy that fits (24.3 - 4 headroom) | Read from the SSD |
|---|---:|---:|---:|---:|
| IQ2_XS | 32.4-35.5 | 24.0-27.1 | 20.3 | ~3.7-6.8 GiB |
| IQ3_XXS | 39.7-43.0 | 31.3-34.6 | 20.3 | ~11-14 GiB |

- **IQ3_XXS**: no. Its RAM copy alone is as large as the whole 31.25 GiB of RAM.
- **IQ2_XS**: no, by a few GiB. Levers and their limits: `--vram-reserve-mib 1400` gives ~1.6 GiB more GPU cache
  (the 3072 reserve exists because a Slack launch ended the KDE session); headroom 0.1 GiB (the community config's
  value) gives ~4 GiB, against the 2026-10-15 OOM kill of the desktop. Both together reach the low end only with
  an empty desktop. Not safe as a daily setup.
- Upstream supports this mapped mode for IQ2_XS on 32 GB + 24 GB GPU (`MODELS.md`), not for IQ3_XXS.
- Check on the first start: the `prefill plan inputs` line's `file tier` is the measured SSD share, and
  `resident RAM: ... blob reads from the file` counts reads per request.

Disk after deleting the Coder: 90 GiB free on `/home` at first, 106 GiB minutes later (btrfs released the space
late), 114 GiB after removing old engines, sources and caches (2026-10-30). IQ2_XS needs ~67 GiB (shard 1 36.5 +
pack ~31, pack estimated at the Coder's 85% of shard 1); IQ3_XXS ~81 GiB.

**Field evidence (scouted and source-checked 2026-10-30): SSD reads cost less than feared.**

- Upstream `DETAILS.md` (0.2.1 row, #3060; author-measured, not reproduced here): RTX 3060 12 GB, 32 GB RAM,
  Linux NVMe, 20.5 GiB of experts in RAM, both sizes read in place, 120 ShareGPT requests: IQ2_XS decode 48.71 ->
  51.40 tok/s, IQ3_XXS 33.07 -> 38.71 tok/s, without -> with `STRATA_RAM_ADAPT`; storage reads 408 -> 308 GB
  (IQ2_XS) and 1105 -> 717 GB (IQ3_XXS). A 24 GB card holds about twice the GPU experts, so both should read less
  from the SSD here (inference).
- `bench/results/2026-10-08-community-rtx4070-iq2-xs`: RTX 4070 12 GB, 32 GB DDR4, IQ2_XS, 20 GiB RAM copy,
  ~48 accepted tok/s at a 28,912-token prompt (modified engine, Windows).
- [#4167](https://github.com/Niko1221/Strata/issues/4167) (field, not a controlled A/B): RTX 5090, UD-IQ4_XS with
  parallel slots, 4.7 GiB file tier decoded 19-39 tok/s against 100-144 at 0.6 GiB. Keep `--parallel 1`.
- No RX 7900 XTX run on 32 GB RAM in mapped mode was found.
- SSD wear is not a cost of the mapped mode: decoding only reads the expert files, and swap here is zram (no disk
  swap). Writes happen once per install (~91 GB for IQ3_XXS: shard 1 47 + `experts.bin` ~44), about 0.03% of the
  `/home` drive's rating (Kingston A2000 500 GB, 350 TBW per
  [Kingston](https://www.kingston.com/en/company/press/article/56606)). The cost is speed: upstream's 32 GB run
  read 6-9 GB per request with IQ3_XXS against 2.5-3.5 GB with IQ2_XS. Sustained reads may heat the drive and
  slow it (no heatsink; not measured). Current wear: `sudo smartctl -a /dev/nvme1n1`, "Percentage Used".
- Quality: no SWE-bench, LiveCodeBench or HumanEval number exists for any full-expert size; upstream `GYRO.md`
  puts Gyro-M "against IQ3_XXS | KL 0.157, level". The Coder keeps half the experts "stored at 3.5 bpw" (ISTA card).
- v0.2.8 notes change nothing for the mapped mode (only the expert-cache reserve fix #4474 and a 16-row HIP batch
  window). gfx1100 risks: [#4556](https://github.com/Niko1221/Strata/issues/4556) (IQ3_S decode 60+ tok/s on
  0.1.3x vs. 34.8 on the 0.1.48 default engine; maintainer: "on our list for the next update") and
  [#3463](https://github.com/Niko1221/Strata/issues/3463) (machine restarts while serving; the reporter's fix is a
  ≤ 2000 MHz clock cap). Compare engine versions before blaming a model.

Effect: IQ3_XXS is a real candidate despite the SSD share; IQ2_XS is the one Strata's check keeps out of the SSD
(below). **Chosen 2026-10-30 (user): IQ2_XS next, not started yet**; IQ3_XXS stays the later quality option.

**Install plan for IQ2_XS (not started):**

1. Copy `<S>/engine/` aside (`scripts/strata.py update` backs up only configs), then `python3 scripts/strata.py
   update` to the current upstream; re-run `./setup.sh --check --backend hip` and re-check the F0 flag list.
2. Download shard 1 (39.23 GB, LFS sha256 `92cee27a…`) yourself, check the hash, and pass its folder plus the existing
   shard 2 with `--gguf-dir` (as for the Coder in [`../sop/strata.md`](../sop/strata.md)); `--vision no`; keep
   262K, KV int8, `--vram-reserve-mib 3072` and `STRATA_RESIDENT_HEADROOM_GIB` from `models.toml`.
3. First start, from the log: `file tier` (0 GiB = no SSD reads), `resident RAM: ... blob reads from the file`,
   `VRAM free with everything loaded` ≥ 3 GiB (the dense part differs from the Coder's), min `MemAvailable`.
   Also confirm `tool_call_recovery` is on (default from v0.2.8; upstream: 98.3% of 1,462 agent turns read as
   intended with it, 92.9% without) and count valid tool calls in the first real harness session: the worst
   report, [#2685](https://github.com/Niko1221/Strata/issues/2685) (IQ3_S, pre-0.2.8), completed 0/10 tasks.
4. Short-context smoke and decode, then speed at ~120K/~240K, 240K retrieval, the coding suite as a regression gate
   (six tasks cannot rank quants finely; Astra review 2026-10-30). If decode disappoints, A/B the saved engine
   against the new one on the same model before blaming the quant (#4556).
5. Then a `[strata.iq2_xs]` entry in `models.toml`, the tuning plan's F2/F4 re-based on it, and the docs
   (`DECISIONS.md`, STATUS, README, CHANGELOG).

Qwen4 (C1) pre-empts this plan if it ships: officially "in training" with no date (Alibaba, 2026-09-22, page not
opened); a "next week" date from 2026-10-29 is an unconfirmed attendee report.

**Strata's own check on this PC** (`./setup.sh --check --backend hip`, v0.2.4.2, 2026-10-30, read-only): IQ2_XS
"fits in the low-RAM mode (the GPU holds ~51% of its experts, the rest stays in RAM)"; IQ3_XXS "(the GPU holds
~42% ..., the rest is read from the SSD as needed)"; Gyro-M ~56% and Q2_0 ~53%, rest in RAM; IQ3_S does not fit.
Its GPU share is larger than the Coder's measured 11.8 GiB cache at 262K + 3 GiB reserve would give, so the arithmetic
above is the conservative bound; the first start's `file tier` settles it. Disk by `setup.py`'s own rule (missing
files + `experts.bin` of `arena_gb` + 1 + margin 2; shard 2 already present, `--vision no`): IQ3_XXS ~93 GB,
IQ2_XS ~78 GB, against ~96 GB free. `strata launch --plan` printed no RAM or disk figures and counts shard 2 again.

## IQ2_XS on v0.2.8 (2026-10-30)

Measured on this machine; raw data and commands:
[`results/20261030-strata-iq2xs-baseline/`](../../results/20261030-strata-iq2xs-baseline/).

- **Install**: shard 1 at ISTA revision `ed59f920` (sha256 `92cee27a…`, verified), shard 2 hardlinked from the Coder
  folder (identical file). `experts.bin` 33.02 GiB; `/home` was left with 14 GB free.
- **Fit**: setup's arithmetic picked the resident mode, but the engine found the 20.67 GiB complement did not fit
  and copied 18.53 GiB (GPU cache 9224 slots, 12.35 GiB; 2.1 GiB file tier; 0 of 2823 lent prompt slots
  covered). Setup does not subtract `--vram-reserve-mib` when it sizes the low-RAM mode (`setup.py:9576`,
  source-checked).
- **Stability**: a 121,709-token cold prompt failed with the automatic copy (stalled at 56,320 tokens, 8.6 GiB
  of the engine in zram), with `--resident-budget-gib 14` (stalled at 18,432, watchdog exit -6) and in mapped mode
  (stalled at 24,576, server silence kill). The cause is ROCclr's userptr lock on pageable copy sources
  (SOP, `GPU_PINNED_MIN_XFER_SIZE`). With it, mapped mode read the prompt at 672 tok/s.
- **v0.2.8 changes that matter here** (release notes, source-checked): `tool_call_recovery` on by default (a smoke
  tool call returned a valid `tool_calls`); HIP batch window 16 rows; expert-cache reserve fix #4474. gfx1100 has no
  architecture defaults (`src/core/arch_defaults.cpp`), so `STRATA_PF_GEMM`, `STRATA_PF_FUSED` and the hipBLASLt
  table (`STRATA_HIPBLASLT_TABLE`, auto only on gfx1151) are opt-in; `--prefill auto` never picks a chunk above
  8192 (#4683, open). T=0 text is not reproducible on this engine (#4673, open), so SHA equality is not a test.
- **UI**: no install. The server already serves a chat page at `http://127.0.0.1:8080/` and the checkout's CLI
  offers `strata monitor`. The desktop AppImage (v0.2.8) uses its own engine and model folders and binds only
  127.0.0.1 (repo read, not run), so it would duplicate ~70 GB and add RAM use on a RAM-bound machine.

## Quality gates 2026-10-30/31

Same config as above (`[strata.iq2_xs]` at `91565a6`); commands, raw data and per-task table:
[`results/20261030-strata-iq2xs-quality/`](../../results/20261030-strata-iq2xs-quality/README.md).

- **Coding suite: regression.** Seed 1: 4/6 (27B 6/6). The rule's reruns (seeds 2 and 3 of the failed tasks, both
  arms): CS3 1/3 against 3/3, CS5 2/3 against 3/3; `--compare` says "candidate rejected (regression)". In 11 of its
  responses IQ2_XS wrote a call to a tool that does not exist (`run_file`, once `read_path`) as raw `<tool_call>`
  text; v0.2.8's `tool_call_recovery` mapped 7 of them to some existing tool (`run_file` -> `run_tests`), and the
  other 4 came back as plain text with `finish_reason: stop`, which ends the episode: all three failures. No
  loops, no stall. When it called real tools, it solved the tasks.
- **Retrieval at 240K**: 12/12 exact on 3 of 5 documents (run stopped at the user's time limit; 2 documents pending).
- **Cold 240K reads in this test took 6-25 min** (370, 809 and 1,488 s for the first three documents) against
  26 min for the bench's 245,002-token C-source prompt: the expert set a prompt routes to, and so how much of it
  streams from `experts.bin`, depends on the text (inference from the spread, not isolated).
- **`STRATA_RAM_ADAPT`** moves experts in and out of the resident RAM copy; both code paths require that copy
  (`src.complement_ready()`, `src/program/generate.cpp` lines 16588 and 16661), so in mapped mode it does nothing.
  Test it only together with the resident mode. Source-checked, not run.
- Not run in this session (user's time limit): the speed arms and `--calibrate`. The sysctl candidate was not
  applied, so its before/after check is pending too.

## Review 2026-10-31: the xyzzing gfx1100 fork's `refresh-0145` branch

Desk review, nothing run. The fork's default branch is now `refresh-0145`: 48 commits ahead of and 2,491 behind
Niko1221/Strata `main` (merge base `477ac13c`, 2026-10-16; GitHub compare API); no release after
v0.1.39-rocm.1. Its figures (README: decode 102-142 tok/s at 1K, 44-45 at 262K, prefill ~2.3-2.4K tok/s) come from
IQ3_S with 96 GB of RAM, so the experts never stream from disk; here IQ2_XS runs in mapped mode on 31 GiB. Checked
against the local clone at v0.2.8:

| Fork item | In upstream v0.2.8? | Use here |
|---|---|---|
| `STRATA_ROUTE_PRIOR=0.5` (cache-conditioned routing; fork: +22.2% @1K, +25.6% @32K, +0.2% @128K decode, battery 7/8 = base) | Yes, opt-in: on by default in 0.2.7, off again since 2026-10-29 because it changes which experts run (`include/strata/core/defaults_026.hpp`, `sm120_series.hpp`) | The one candidate: biasing routing to resident experts could cut cold reads in mapped mode (inference). Changes the output, so it needs the coding suite, which IQ2_XS already fails |
| `STRATA_GDN_CHUNKED`, `STRATA_PF_GEMM`, `STRATA_PF_PAD`, `STRATA_SH_STREAM`, `STRATA_ROUTE_TAIL_SKIP`, `STRATA_HIP_WMMA` | Yes (env names found in `src`/`include`) | Nothing to port; opt-in env switches |
| PcieAuto default-on for gfx1100 | Yes, opt-in with `STRATA_PCIE_FRAC_DEFAULT=auto` (fork: "no regression" gate only) | Env switch, no measured gain on gfx1100 |
| Top-k register kernel at 262K decode (`STRATA_TOPK_DECODE_REG`, #2514 port) | Covered: `block_topk_reg_kernel<TK_PER_MAX>` with `STRATA_TOPK_REG_MIN_BLOCKS` (`src/kernels/cuda/qsa_select.cu`) | None |
| fp16 rocWMMA QSA select scorer for gfx110x (`qsa_block_scores_wmma`) | No: upstream's `STRATA_SELECT_WMMA` arm is gfx12 and bf16; fork: +11.2% prefill @128K (0.1.39 line), 1.64x faster than the bf16 arm at phase level | The only code upstream lacks; not portable without a 2,491-commit rebase. Upstream watch item |
| Short-read chooser (`ShortReadCost`) | No | Fork measured parity on this card (fixed 64 near-optimal) |
| GDN WY recurrence, fused-int8 MoE WMMA, INT8-Q scorer, HC-up bench | No | Rejected or dormant in the fork itself |

Conclusion: no reason to run the fork; it trails upstream by 2,491 commits, including the v0.2.8 fixes this setup
depends on (`tool_call_recovery`, ROCclr pinned-copy workaround). Track the gfx110x fp16 select arm upstream, and
treat `STRATA_ROUTE_PRIOR` as an untested env candidate for the speed arms.

## Unsloth UD-IQ2_XS on v0.2.11 (2026-11-05)

Measured; the numbers, the log excerpt and the arm script:
[`results/20261105-strata-unsloth-ud-iq2xs/`](../../results/20261105-strata-unsloth-ud-iq2xs/README.md).

- **Install**: Unsloth `unsloth/Qwen3.8-Flash-Next-GGUF` revision `d9620119` (v0.2.11's pin), 75.8 GB, shards
  verified by SHA-256. Setup wrote **no `experts.bin`**: `--low-ram mmap does not apply to UD-IQ2_XS: it always reads
  part of its experts from the files`, so every expert read is an in-place read of the shards and all three must
  stay on the NVMe.
- **Engine and drafter**: engine 0.1.57. Setup's start script writes `--spec 4 --mtp`, but the engine never gets
  those: the server picks the drafter at start (`serve/server.py:3781`, `drafting.apply`) and DFlash2 is Auto on
  gfx1100 since v0.2.10. Both arms ran DFlash2 alone (`--spec 6`, `--draft-fallback none`, no MTP layer), 800 MiB of
  VRAM, draft acceptance 79-81% (base) and 66-73% (squeeze).
- **Memory and speed**: two arms. Setup config (262K, reserve 3072, `--resident-budget-gib 8`, headroom 6): GPU
  cache 11.15 GiB, RAM copy 8.00 GiB, file tier 20.2 GiB, page cache 12.5 GiB, plan ~104.9 GB read per
  32,768-token prompt; short decode 2.6 / 5.7 / 6.4 / 8.2 / 6.0 tok/s. Squeeze arm (131K, reserve 2048, budget 14,
  headroom 4): GPU cache 13.92 GiB, RAM copy 14.00 GiB, file tier 11.5 GiB, page cache 7.4 GiB, plan ~67.2 GB,
  2260 MiB of VRAM free, `MemAvailable` 7.6 GiB; warm decode 10.8 / 10.8 / 7.1 tok/s. Each request read 25-28 GB
  (squeeze) or 24-51 GB (base) from the drive and spent 15-50 s of its decode waiting on those reads.
- **Why it lost**: 39.4 GiB of experts against the ISTA IQ2_XS's 33.02 GiB, and only 11-14 GiB of it fits the GPU
  cache plus 8-14 GiB the page-locked copy. ISTA's 18.53 GiB copy left a 2.1 GiB file tier; the smallest here is
  11.5 GiB, so the drive, not the drafter, set the speed. The engine also kept the page-cached read path although
  it measured `direct reads 1.18 GB/s, cached-path reads 0.33 GB/s (3.57x)`.
- **Rejected**: below the user's floor of 15 tok/s, and tuning context alone does not close the gap (the squeeze
  arm gave up half the context and the reserve for +32%). Deleted with every other Flash-Next set the same day;
  the clone and engine stay for Qwen4.
- **The next round's first arms** (unmeasured; the results folder gives the exact switch for each):
  `STRATA_UNBUFFERED_LOAD=1` against the page-cached file tier; `GPU_PINNED_MIN_XFER_SIZE` unset (carried over from
  the mapped mode); `--resident-budget-gib` 10 and 12 at headroom 4 and 6; `STRATA_ADAPT_OVERLAP_RESIDENT=1` and
  `STRATA_RAM_ADAPT=1` in the resident mode; the drive measured and pinned with `STRATA_SSD_GBPS`, because the plan
  prices it `1.50 GB/s (assumed)`; and a same-hardware report for the set, since the field reports so far are the
  smaller ISTA IQ2_XS on an RTX 4070 12 GB / 32 GB.

---

Merged from `docs/models/strata-qwen-flash-next.md` on 2026-12-09 (its whole body, without its own heading
line and pointer list, which this merge replaces); that live path is now a stub. Headings and anchors are
unchanged, so old links keep resolving.

Flash-Next runs on one 24 GB card with Strata: the MoE experts are streamed from host RAM and SSD, and upstream
publishes many quants (including pruned coding variants) plus its own recommended settings. This doc is the record
of what we measured on one 32 GiB host, where the experts did not all fit RAM: our last two sets read them from the
SSD and decoded 2.6-12.8 tok/s, below the 15 tok/s floor, so the numbers below mostly measure that limit rather than
the engine. The one set that did fit host RAM (ISTA IQ2_XS on v0.2.8) reached 59-65 tok/s warm short but failed the
coding suite. For a new attempt start from [Strata](https://github.com/Niko1221/Strata): its latest release, quant
list and recommended settings.

## Current state (2026-11-05)

- **Tuning guide**: how Strata places experts on this card and which switches matter (gfx1100 defaults vs. a tuned
  7900 XTX at 87-100 tok/s): [`strata-tuning-gfx1100.md`](../models/strata-tuning-gfx1100.md).
- **Role**: optional second engine on `:8080`, never the default; one of the repository's focus models with
  the 27B and Qwen4 ([`DECISIONS.md`](../DECISIONS.md), 2026-10-29).
- **Not installed (2026-11-23).** The SC117 set below was measured with its dense shard on the HDD, which is not a
  valid Strata measurement ([NVMe rule](../sop/strata.md)); its pack was removed afterwards and the GGUF set is kept
  on the HDD until it is copied to the NVMe and measured again.
- **Measured on the HDD (2026-11-22): the abliterated SC117 IQ2_XS set on v0.2.19 + engine 0.1.65.**
  Clone at **v0.2.19** (`c6f6427d9`), engine **0.1.65** built from the checkout, pack and `experts.bin` (35.45 GB) on
  the NVMe, no `[strata.*]` table, run config left in `~/IA/Motores/Strata/terminal/strata-iq2_xs.json`. Measured
  **5.8-12.8 tok/s decode** (short requests), **324.2 tok/s prefill and 12.8 tok/s decode at a 69.7K fill** — below
  the 15 tok/s floor and 5-10x under the 2026-10-30 v0.2.8 short decode. Storage-bound, not kernel-bound:
  `0.0 GiB RAM copy`, file tier 20.3 GiB against a 14.8-18.7 GiB page cache, `page cache held 0.0 MB`, 39-191 GB read
  per request, and `drive 0.15 GB/s` because the `--native` shard is on the rotational HDD
  ([section](#2026-11-22-sc117-on-v0219-measured-below-the-floor),
  [results](../../results/20261122-strata-0219-sc117/README.md)). Procedure: [`../sop/strata.md`](../sop/strata.md).
- **Last trial (2026-11-05)**: Unsloth UD-IQ2_XS rejected for speed — short decode 2.6-8.2 tok/s, 7.1-10.8 with
  the squeeze arm (131K context, 14 GiB RAM copy), against the user's 15 tok/s floor, with a file tier of 20.2 GiB (base) /
  11.5 GiB (squeeze) that the page cache could not hold: the OS read 24-51 GB (base) / 25-28 GB (squeeze) from the
  drive per request
  ([trial](#unsloth-ud-iq2_xs-on-v0211-2026-11-05),
  [results](../../results/20261105-strata-unsloth-ud-iq2xs/README.md)).
- **Last faster Strata set** (ISTA IQ2_XS on v0.2.8, measured 2026-10-30, deleted 2026-11-05): 59-65 tok/s warm
  short, 43-45 at ~120K, 36.7 at 240K, 128K retrieval 8/8, but the coding suite failed against the 27B
  ([IQ2_XS on v0.2.8](#iq2_xs-on-v028-2026-10-30), [quality gates](#quality-gates-2026-10-3031)).
- **Check first for any future model on this PC**: the experts *off* the GPU must fit the host room. Both numbers
  are in the start log's `prefill plan inputs` line (`N GiB experts, M GiB in the GPU caches, K GiB RAM copy ...,
  file tier F GiB; P GiB available for the page cache`). F is capacity, not traffic: when F is larger than P the
  page cache cannot hold the file tier and requests read from the drive (here 24-51 GB per request; the `file tier
  I/O this request` line has the measured bytes). Here 39.4 GiB of experts against an 11-14 GiB GPU cache left F at
  20.2 GiB against P 12.5 GiB, and warm decode at 8.2 tok/s.
- **Unsloth sets share tables**: each Unsloth Dynamic set's last shard is the same 28.8 GB n-gram/PLE table
  (UD-IQ2_XS shard 3, sha256 `05716382…`; UD-IQ1_M and UD-Q2_0 identical), so only a set's own shards download.
- **Limit on this machine**: RAM (31.25 GiB usable), not VRAM.
- **Best known setup (2026-11-07, not installed)**: ISTA IQ2_XS (GSQ-RCO, ~68 GB + ~6 GB MTP layer) on Strata v0.2.12
  or newer, with the 2026-10-30 run config (mapped mode, 262K, KV int8, `--vram-reserve-mib 3072`, `--prefill auto`,
  `GPU_PINNED_MIN_XFER_SIZE=1048576`; [IQ2_XS on v0.2.8](#iq2_xs-on-v028-2026-10-30)) plus `undeclared_tool_calls:
  "call"` and `--ram-keep-gib` when a browser stays open. It is the only Flash-Next set measured fast here (59-65 tok/s
  warm short, 36.7 at 240K). Its open question is the coding suite on v0.2.12, where the tool-call parser fixes may
  change the 2026-10-31 failure. Retest with Qwen4, new quants or a new Strata version
  ([switches](../models/strata-tuning-gfx1100.md#other-switches-worth-an-arm)).
- **Zero SSD expert reads (2026-11-20)**: only resident mode avoids them; it stalled here on v0.2.8 and on another
  RX 7900 XTX + 32 GB on v0.2.9, and it is proven with 32 GB only on CUDA. Retest arm, not run:
  [review 2026-11-20](#review-2026-11-20-resident-mode-on-32-gb-ram-v0217).
- **v0.2.19's RDNA3 claims are unmeasured here (2026-11-22)**: the run that reached the server was storage-bound
  (dense shard on an HDD, nothing resident, 39-191 GB read per request), so it says nothing about 0.1.65's claimed
  1.44-2.10x prefill / +17-22% decode. A fair A/B needs the dense shard on the NVMe and the file tier inside the page
  cache. The Arch `libamdhip64` is now applied through the run config's `lib_dirs`
  ([section](#2026-11-22-sc117-on-v0219-measured-below-the-floor)).
- **Agent quality floor (2026-11-07)**: 2-bit sets fit this machine, but no 2-bit set has an agentic evaluation and the
  field evidence puts the floor for agents at IQ3_S, which does not fit 32 GB without SSD reads
  ([sources](../SOURCES-community.md#flash-next-low-bit-quants-for-agents-2026-11-07)).

## Credits and upstream

- **Engine**: [Strata](https://github.com/Niko1221/Strata) by Niko1221 and the Strata
  contributors, MIT license. Reviewed at tag
  [`v0.1.25`](https://github.com/Niko1221/Strata/tree/8fc40dde5e8897a097ec0ea6ea27f9313d171268)
  (`8fc40dd`) and
  [`v0.1.26`](https://github.com/Niko1221/Strata/releases/tag/v0.1.26) (`ac8b251`).
- **AMD HIP backend**: merged from Strata PR #121 (Konstantinos Korres), superseding PR #94.
- **Model**: [Qwen3.8-Flash-Next](https://huggingface.co/Qwen/Qwen3.8-Flash-Next) (Qwen), and the
  expert-pruned coding variant
  [Qwen3.8-Flash-Next-GSQ-RCO-Coder-GGUF](https://huggingface.co/ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-Coder-GGUF)
  (ISTA-DASLab). Check each model card's license before redistributing anything.

If this is ever integrated, Strata stays the upstream: this repository would only add a launcher
profile and measurements, never a fork of the engine.

## What Strata is

Not llama.cpp. Its own engine for a large MoE model (24,576 experts, 10 per token) on a
consumer GPU plus system RAM:

- **VRAM**: attention/DeltaNet mixers, routers, shared experts, output head, MTP draft layer,
  KV cache, and an expert cache filled with the most-used experts.
- **RAM**: every expert, pinned; the CPU computes experts missing from VRAM in parallel with the
  GPU.
- **Disk**: shard 2 of the GGUF, a 28.8 GB n-gram/PLE lookup table, "a few rows per token, read
  unbuffered past the OS cache (`--ple-io direct`, the default ...)" (Strata `docs/DETAILS.md`, v0.1.41).
  An NVMe SSD is strongly recommended upstream.

It does **not** run in this repository's `llama-server` binaries. The GGUF alone is not enough:
Strata's setup also builds a native pack (`tools/iq_pack.py`), an MTP runtime and uses a
per-model expert profile. On AMD it is Linux-only, gfx1100 only (RX 7900 XT/XTX), one GPU, no
vision (`setup.py`: `AMD_ARCHS = ("gfx1100",)`).

## Upstream claims vs. upstream evidence

A post by the Strata author announced: "Run Qwen3.8-Flash-Next on 8GB+ AMD GPU. RX 7900 XTX runs
the model at a sustained 52-60 output tokens per second + 1250 prompt processing tokens per
second. Enable KV Cache - k8v4 for +10% boost in performance with no quality loss."

| Claim | Upstream evidence | Status |
|---|---|---|
| "8GB+ AMD GPU" | The AMD backend only accepts gfx1100 (RX 7900 XT 20 GB / XTX 24 GB). 8 GB is the NVIDIA minimum | Refuted (source read) |
| 52-60 tok/s output on an RX 7900 XTX | `docs/AMD_HIP_PERFORMANCE.md`: 55.5-59.2 tok/s. Conditions: 128-token output cap, temperature 0, reasoning disabled, 4,210/8,830-token prompts, OrcaRouter IQ3_XXS, 64 GiB RAM, Ryzen 9 7950X3D, 272 W cap | Verified (source read), narrow conditions |
| 1,250 tok/s prompt processing | Published table: 447.5-966.5 tok/s. Commit `e5dcc0c` claims +42-59% from a hipBLASLt 100200 tuning table, without a published re-run | Hypothesis (not in published data) |
| `--kv k8v4` (INT8 K + Hadamard-rotated Q4_0 V) gives +10% with no quality loss | Measured only on an RTX 3090, Coder IQ1_M, 198K: 85 → 99 tok/s, same needle results, prompts 2-5% slower. The gain comes from 23% less KV memory leaving room for more experts in VRAM, not from faster attention. Not measured on AMD. Disables KV streaming (default from 64K) | Hypothesis on AMD; quality evidence is needle tests only |

## Fit on a 24 GB RX 7900 XTX with 32 GiB RAM (31.25 GiB usable)

- **Before v0.1.25**: every expert pinned in RAM; RAM must hold shard 1 plus ~10 GB. Coder IQ1_M
  shard 1 is 29.6 GB, so it does not fit. Upstream: a bigger GPU "doesn't lower the RAM needed".
- **v0.1.26 low-RAM mode** (`--low-ram`, chosen automatically by setup): experts are memory-mapped
  from the pack's `experts.bin` (+23-50 GB of disk) instead of copied to RAM. Coder committed
  memory drops from 36 GB to ~13 GB, same answers. Near-normal speed is only claimed where the
  GPU holds all Coder experts (RTX 5090, 32 GB). With a smaller GPU "most experts come from the
  SSD and it is much slower".
- On a 24 GB card, non-expert weights and the KV cache also use VRAM, so part of the experts
  comes from the page cache or disk (the n-gram table bypasses the page cache, see above).
  **Not measured** by upstream for this combination.
- **Disk**: needs roughly 30 GB (shard 1) + 29 GB (shard 2) + 23 GB (`experts.bin`) + ~6 GB
  (MTP layer) on an **NVMe SSD**. A rotational HDD is ruled out: the access pattern is random
  reads every token. Reads do not meaningfully wear an SSD; writes are a one-time download and
  pack build.

- **v0.1.30 resident low-RAM variant** (`--resident-experts`, chosen by setup when it fits;
  `--low-ram resident|mmap` forces one): at start the engine copies the experts the GPU does not
  hold from `experts.bin` into RAM, so steady-state generation reads nothing from the SSD. Upstream
  [DETAILS.md](https://github.com/Niko1221/Strata/blob/main/docs/DETAILS.md): "a 32 GB PC with a
  24 GB GPU runs Q2_0, IQ2_XS and the Coder this way (~16-18 GB of experts in RAM, the GPU holds
  the other ~18 GB)"; IQ3_XXS stays mapped on 32 GB. The engine leaves 4 GB of free RAM
  (`STRATA_RESIDENT_HEADROOM_GIB`) and falls back to the mapped mode when the copy does not fit;
  the server log reports `resident RAM: ... blob reads from the file` (0 in steady use). On ROCm
  setup keeps the copy pageable (`STRATA_RESIDENT_PIN=0`). This removes the disk-read objection
  above for Q2_0, IQ2_XS and the Coder. **Not measured** on this machine; with 31.25 GiB usable
  and ~16-18 GB of experts it is tight, so check the log line before trusting any speed.
  Later evidence: resident stalled here on v0.2.8 ([IQ2_XS on v0.2.8](#iq2_xs-on-v028-2026-10-30)), and the quoted
  sentence is no longer in `DETAILS.md` ([review 2026-11-20](#review-2026-11-20-resident-mode-on-32-gb-ram-v0217)).
- v0.1.30 also streams every expert from 1024-token prefill chunks (upstream: +17-28% on 1-4K
  prompts, same output). No new RX 7900 XTX generation figures were published.

v0.1.26 also batches the MTP draft layer's prompt pass (upstream: +13-19% prompts on the RX 7900
XTX, 30/30 HIP tests passed). Generation speed is unchanged.

## Alternative without Strata: plain llama.cpp

Per the ISTA-DASLab model card, standard llama.cpp also runs these GGUFs, with
`-lm mmap --lazy-mode on` keeping shard 2 memory-mapped on disk and `--n-cpu-moe` offloading
experts to the CPU (see [`SOURCES.md`](../SOURCES.md#ideas-for-future-moe-models-not-pursued-2026-09-29);
flags seen in b11146's `--help`, re-check on the pinned engine). That path fits this repository's
existing launcher with no new engine, but has no adaptive expert cache or KV streaming, so it is
expected to be slower than Strata. Unmeasured either way; if a trial happens, measure both.

Update 2026-10-30 (scouted, PR source-checked): the GPU cache for host experts, `--moe-cache-mib`, merged on
2026-10-07 ([PR #29887](https://github.com/ggml-org/llama.cpp/pull/29887)) and our b11846 has it, so the "no
adaptive expert cache" point above is outdated. Measured in that PR: Flash-Next Q4_0 RTX 4090 25.0 -> 40.7 tok/s,
RTX 5090 67.8; on AMD (R9700 32 GB, 32 GB RAM, Coder, Windows HIP) 27.6 tok/s warm but 14.2 after a 4.5K prompt.
Field: RTX 3090 Ti 15 tok/s at a 30K prompt (Unsloth discussion, not verified). Still below Strata's 32 GB figures;
early builds aborted with quantized KV on this model (PR #27742 comments, fix status not checked). Strata stays.

## Relevance to the current Qwen3.8-27B profile

None of this transfers to `qwen38-iq3s-mtp` / `262k-q8q51-mtp`:

- The k8v4 gain is an MoE expert-offload effect. The 27B is dense and fully in VRAM.
- The K 8-bit / V 4-bit idea is already applied here as KV `q8_0/q5_1`. Going to V 4-bit
  (`q8_0/q4_1`) doubles KLD over q8/q8 with peaks up to 0.63, and only frees VRAM — see
  [`measurements/kv-quality.md`](../measurements/kv-quality.md).
- The hipBLASLt table cannot be applied to llama.cpp: it is Strata's own file format
  (`STRATA_HIPBLASLT_TUNING_V1`, read by `src/prefill/gemm.cu`), not a hipBLASLt override. See
  the 2026-10-06 review below.

## Decision criterion for an on-hardware trial

The current 27B profile does **76.3 tok/s at empty context** and **33.2 / 54.7 / 22.5 tok/s
(essay/copy/code) at 240K fill** (native TILE engine, 2026-10-24; see [`STATUS.md`](../STATUS.md)); this
section was written against the b11454 numbers (68.9; 25.9 / 45.9 / 19.3). Upstream's best AMD figure for Flash-Next (55-59 tok/s,
4-9K prompts, 64 GiB RAM) is below the 27B's empty-context speed. A trial is only worth
integrating if, on this hardware, the Coder IQ1_M in low-RAM mode on NVMe:

1. sustains **more than 60 tok/s** of generation on real coding requests, and
2. holds a usable speed at long context (compare against the 27B at the same depth), and
3. passes the repository's own quality checks (`bench/longctx_quality.py`), not only upstream's
   needle tests.

Otherwise it is not worth the extra engine, disk footprint and RAM pressure.

**Revision 2026-09-30.** Criterion 1 compares against the 27B at empty context, but long agent
sessions run deep, where the 27B falls to ~20 tok/s and the KVMem candidate reaches 45.5 tok/s at
244K ([`ENGINES-EXPERIMENTS.md`](../ENGINES-EXPERIMENTS.md#kvmem-trial-round-2-and-final-round-2026-09-30-not-adopted)).
The planned trial therefore uses v0.1.30's resident variant with IQ2_XS or the Coder, confirms 0
file reads in the log, and measures generation tok/s at 128K+ fill plus `bench/longctx_quality.py`,
against both the current profile and the KVMem candidate at the same depths.

**Model choice for this machine (2026-09-30).** IQ2_XS is ruled out: shard 1 is 39.2 GB, so
~16-18 GB of experts must sit in RAM next to the engine's 4 GB headroom, ~1.7 GB of KV at 128K and
a desktop that already uses ~10 GiB, on 31.25 GiB usable; it would most likely fall back to the
mapped mode, and a trial would measure SSD reads rather than the resident variant. The Coder
IQ1_M (shard 1 29.6 GB, ~12 GB of experts in RAM) fits with margin and matches the coding-agent
workload. The pack needs ~90-100 GB on an NVMe drive (not the rotational HDD). Priority: the
KVMem agent run (T6) first; the Coder trial is plan B if T6 fails, with the bar set at more than
45 tok/s at 128K+ fill plus a `bench/longctx_quality.py` pass.

## Review 2026-11-14: abliterated Flash-Next GGUFs (control vector vs. weight transplant)

Desk review of two community abliterated builds of the ISTA GSQ-RCO set; cards read 2026-11-14 via the Hugging
Face API and README (`source-checked`), nothing run here. alesha-pro, `lastModified` 2026-10-04,
SC117 at revision `90a3350c`, 2026-10-24.

| | [alesha-pro](https://huggingface.co/alesha-pro/Qwen3.8-Flash-Next-abliterated-GSQ-RCO-Strata-GGUF) | [SC117](https://huggingface.co/SC117/Qwen3.8-Flash-Next-GSQ-RCO-abliterated-GGUF) |
|---|---|---|
| Weights | Q2_0, IQ2_XS, IQ3_XXS and IQ3_S copied byte for byte from ISTA `ed59f920` (card's `SHA256SUMS`, not re-hashed here) | 144 residual-writing tensors transplanted from the OrcaRouter uncensored set; the other 1,079 byte-identical (per-tensor blake2b) |
| Abliteration | 480 KB refusal direction from Huihui, applied at run time over layers 4-44 (`--control-vector-scaled <path>:1.0 --cvec-mode project --cvec-dir per-layer`) | Written into the weights |
| Engines | Strata only: stock llama.cpp `--control-vector` adds instead of projecting, so the files behave as the original model | Stock llama.cpp and Strata |
| Shard 1 (GB) | ISTA's, unchanged (the vector is a separate file) | IQ2_XS 39.67, IQ3_XXS 47.34, IQ3_S 55.06, Q2_0 38.02 (+0.25-0.44 vs. upstream); shard 2 (28.8 GB table) byte-identical across tiers |
| Evidence | Author, one RTX 3090, Strata 0.1.38, 10 refusal prompts: 0/10 refusals on IQ3_S and IQ2_XS (original 9-10/10); KL to BF16 Huihui 0.0738 / 0.1923, top-1 93% / 87%; 59 / 87 tok/s at a 32K prompt. Q2_0 and IQ3_XXS not run | A single-prompt spot check |
| License | "other" = Qwen Community License 1.0 | Claims apache-2.0 over a Qwen Community License 1.0 base (discrepancy) |

Conclusion: the alesha-pro route keeps the ISTA weights untouched but works only inside Strata; SC117 is
engine-independent but carries weaker evidence (~4.12M downloads and ~1k likes are the user's listing, not re-read
here). Neither has run on the RX 7900 XTX: no Strata set is installed here since 2026-11-05
([`STATUS.md`](../STATUS.md)), and per the
[2026-10-30 fit check](#fit-check-2026-10-30-iq2_xs-and-iq3_xxs-without-ssd-reads) only IQ2_XS comes close.
Status: open, not locally tested.

## Review 2026-11-20: resident mode on 32 GB RAM (v0.2.17)

Question: can ISTA IQ2_XS run on this PC with no expert read from the SSD (the shard-2 table is always read, a few
rows per token)? Only resident mode (`--resident-experts`, or `--resident-cpu-experts`) does that; mapped mode, the
2026-10-30 config, reads cold experts from the file. Desk review, nothing run.

| Evidence | Status | What it says |
|---|---|---|
| [PR #834](https://github.com/Niko1221/Strata/pull/834), RTX 4090 + 32 GB, IQ2_XS, engine 0.1.39, 2026-10-04 | source-checked | `--resident-experts` up to a 476,820-token prompt, 122.0 tok/s decode; "with the default resident headroom, 0.1.39 left 1.41 GiB `MemAvailable` at 477K. `STRATA_RESIDENT_HEADROOM_GIB=6` left 3.53 GiB". CUDA with a page-locked copy; says nothing about ROCm |
| [#4849](https://github.com/Niko1221/Strata/issues/4849), RX 7900 XTX + 32 GB, CachyOS, Q2_0, v0.2.9 (engine 0.1.55), headroom 4, `STRATA_RESIDENT_PIN=0`, 2026-10-31 | source-checked | Automatic resident "stalled on two independent starts" on 22-38K prompts with multi-GiB process swap (resident copy 16.6-17.5 GiB); a local patch plus `STRATA_FILE_CACHE_OLD_RULE=1` passed 24/24, "not proof that all ROCm stalls have the same cause" |
| [#467](https://github.com/Niko1221/Strata/issues/467), gfx1100 + 32 GB, 2026-10-02 | unverified (scout) | Setup's resident mode never engaged and fell back to mmap ("resident complement 16.20 GiB exceeds available RAM") |
| Strata `main` at v0.2.17 (released 2026-11-20, engine 0.1.63) | unverified (scout read the source, not re-checked) | The 32 GB sentence quoted [above](#fit-on-a-24-gb-rx-7900-xtx-with-32-gib-ram-3125-gib-usable) left `docs/DETAILS.md` (it survives in a 2026-10-06 bench fixture); `docs/MODELS.md` now places 32 GB + 24 GB under the mapped mode. Since v0.2.12 the engine's automatic RAM copy honours `STRATA_RESIDENT_PIN=0` (it was page-locked whatever the variable said), a new guard targets a 30 GB `--resident-experts` stall on 38-47K prompts, setup suggests headroom 6 on PCs with 48 GB or less, and `docs/AMD_HIP_PERFORMANCE.md` recommends the pageable `--resident-cpu-experts` on HIP |
| Tool-call recovery in v0.2.12 (`undeclared_tool_calls`) and more in v0.2.16 | user-stated | Justifies rerunning the coding suite; it does not guarantee a pass, since the 2026-10-31 failure was the model inventing `run_file` |

Conclusion: with 32 GB, zero SSD expert reads are proven only on CUDA, with headroom tuned; on this card resident
failed here (v0.2.8, 120K) and in #4849 (v0.2.9, 22-38K), and no AMD report shows it above 100K. The fixes since
v0.2.12 make a retest reasonable. RAM is the constraint: an ~17.3-18.5 GiB copy + 6 GiB headroom + a ~10 GiB desktop
exceeds 31.25 GiB usable, so the arm needs a lean desktop or a smaller context (in Strata a smaller KV leaves more VRAM
to the expert cache, so less goes to RAM).

Retest arm (not run): v0.2.17 + ISTA IQ2_XS, resident pageable (`STRATA_RESIDENT_PIN=0`),
`STRATA_RESIDENT_HEADROOM_GIB=6`, the 2026-10-30 prompts (22K, 38K, 120K); pass = `blob reads from the file` 0, no
stall, no multi-GiB swap; then the coding suite against the 27B. Mapped mode stays the fallback. Status: open.

Field reports from the same window, relevant to that arm (titles and quotes read by a research subagent; #6429 state
and title source-checked 2026-11-20):

- [#6392](https://github.com/Niko1221/Strata/issues/6392), RX 7900 XTX + 32 GB, Linux HIP, IQ2_XS low-RAM, engines
  0.1.62 and 0.1.63: the engine hangs within 4-10 min of sustained serving; "the graphics driver paused the GPU for
  100-3,000 ms ... while Linux moved memory the GPU uses"; setup defaults left 10 GB in swap. Healthy speed 72-83
  tok/s decode. This is this PC's configuration: the retest arm must serve for more than 10 min, not only 3 prompts.
- [#6429](https://github.com/Niko1221/Strata/issues/6429) (open, no maintainer decision): `STRATA_HIPBLASLT_TABLE=on`
  on gfx1100 IQ3_S reads 4K+ prompts 1.33-1.89x as fast (32K 957 → 1,808 tok/s), decode unchanged, needles 9/9 both
  arms. [#6378](https://github.com/Niko1221/Strata/issues/6378): with a hipBLASLt version other than the table's
  (100200), the switch silently does nothing or makes 110K cold prefill ~25% slower. Try it only with a matching
  library.
- v0.2.16 (engine 0.1.62) replaced the ggml/llama.cpp matrix kernels with Strata's own and lists the RX 7000 changes
  as "Not tested"; [#6067](https://github.com/Niko1221/Strata/issues/6067) (closed) reported gfx1100 cold prefill ~40%
  slower than 0.1.59. A/B before trusting 0.1.63 numbers.
- Strata still lists no Inkling model; Qwen4 is groundwork only (`strata --geometry`, v0.2.13). *(Superseded
  by v0.2.19, 2026-11-22: `strata-inkling` 0.1.65 ships Inkling-2-Mini packs.)*

## Review 2026-11-22: v0.2.18 and v0.2.19

Desk review of the two releases after the last reviewed version (v0.2.17, [review 2026-11-20](#review-2026-11-20-resident-mode-on-32-gb-ram-v0217)).
Release notes read from the GitHub API on 2026-11-22; nothing installed, nothing run, no model downloaded.

### v0.2.18 (2026-11-21): Hy4-Flash, nothing for this PC's RAM

- App/terminal 0.2.18; `strata-engine` and the new `strata-hy4` shape engine at **0.1.64**; Control 0.1.64;
  update feeds 130/126. New 15-package set in `shape_engines`, Linux `hip-rx7900` covers `gfx1100`-`gfx1150`.
- Adds **Tencent Hy4-Flash** (`strata-hy4` 0.1.64): 220B parameters, 12B active, a 64B Engram lookup, up to
  1M context, text + vision, with `DFly2` speculative decoding built in.
- Three packs, all sized for far more RAM than this PC has: **SQ-64 129.61 GB** on disk including
  `Engram-Q8`, "runs from 64 GiB of RAM with an 8, 12, or 16 GiB GPU"; SQ-96 157.16 GB for 96 GiB systems;
  SQ-128 181.23 GB ("0.0879 reasoning mean KL") for 128 GiB+. AMD numbers quoted: 62 tok/s on R9700 /
  RX 9070 XT, 51-60 tok/s on a 128 GB Strix Halo.
- **Verdict**: no action here. 64 GiB of RAM is twice this machine's 31.25 GiB usable, and the release changes
  nothing for Qwen3.8-Flash-Next.

### v0.2.19 (2026-11-22): the RDNA3 Flash-Next release, plus native Inkling

- App/terminal 0.2.19; **`strata-engine`, the new `strata-inkling` and the SYCL `strata-hy4` all at 0.1.65**;
  Control 0.1.65; feeds 131/127.
- **`strata-engine` 0.1.65, AMD RDNA3 (`gfx1100`-`gfx1151`)**: NVFP4 Wave32 FP16 WMMA prefill ("42-44x lower
  approximation error"), `native_h11p_kernel` (`PF_F16=2`), discrete `moe_p1a` `FL=3`, `IQ2_XS` and NVFP4
  single-launch bitwise-exact LDS decode (`em0=8`), `3.10x` Wave32 WMMA `DFlash2`, WDDM coherent host
  staging, OCuLink `PcieAuto`, Windows `gfx1151` defaults — the release note's claim is **"1.44x-2.10x faster
  prefill and +17%..+22% faster decode (97.9 tok/s, peak 103.7 tok/s) on RX 7900 XT"**, with "zero
  environment variables needed".
- **`strata-inkling` 0.1.65**: native Inkling 2 Mini (26.4B, 3.4B active / 5.4B looped-active across 48
  virtual layer visits, 1M context, text + image), loading Strata packs, official `safetensors` (+ `mtp.safetensors`)
  or community `.gguf`, with `--gpus 2` expert parallelism and built-in `W=4` DSpark decoding:
  - **SQ-10** 10.47 GB (9.75 GiB): 100% in VRAM on 12 GiB cards; **SQ-15** 14.35 GB (13.36 GiB): 16 GiB cards,
    96.68% top-1 agreement / 0.00889 test KL; **SQ-20** 19.35 GB (18.02 GiB): "bit-exact lossless native
    `SF4+MX8`" for **24 GiB+ GPUs**, 100.00% top-1 / 0.00000 KL. Vision pack 0.64 GB BF16.
  - Published speed is CUDA/Metal/Intel plus **Radeon AI PRO R9700 (99.0-106.5 tok/s)** and Strix Halo; **no
    RX 7900 XTX or XT figure for Inkling is published** (the 97.9 tok/s line is for Flash-Next).
  - Linux `hip-rx7900` package for `strata-inkling` 0.1.65 is 95,697,377 bytes, i.e. a 96 MB engine download,
    and the packs are separate.
- Unchanged assets stay on their old releases: `strata-hy4` 0.1.64 on 0.2.18, the two DFlash2 drafter packs on
  0.2.16, the frozen DeepSeek 0.1.59 engines on 0.2.13.

### What it changes here

1. **Flash-Next: this is the retest trigger.** A claimed 97.9 tok/s decode on an RX 7900 XT (a smaller card than
   this XTX) is well above the 59-65 tok/s short-prompt / 36.7 tok/s at 240K measured on v0.2.8, and above the
   27B profile's 33.2 tok/s at 240K. The claim names no context, KV type or quant, so it is a hypothesis until
   our arm runs. "Zero environment variables" would also retire the 2026-10-30 `GPU_PINNED_MIN_XFER_SIZE=1048576`
   workaround, which must be checked first (drop it and confirm a 120K prompt does not stall).
2. **Inkling on Strata is now possible but unmeasured**: SQ-20 at 18.02 GiB fits a 24 GiB card on paper, leaving
   about 4-5 GiB for KV, and no gfx1100 latency exists. The measured llama.cpp path (GodGMN fork, 41-42 tok/s at
   262K) is the number a Strata arm would have to beat; the model is parked
   ([owner](../models/inkling-2-mini.md#status-parked-2026-11-22-resume-triggers)), so this is not a reason to install anything.
3. **Hy4-Flash is out of reach** (64 GiB of RAM minimum).

### Next step (planned, not run; attempted 2026-11-22 and stopped at the disk check)

Per the user's choice: **retest the abliterated SC117 Flash-Next set on Strata 0.2.19**, in this order —
F0 (update/install 0.2.19 + engine 0.1.65, re-check every flag of the 2026-10-30 run config against that
version, confirm whether the ROCm xfer-size workaround is still needed); confirm the SC117 IQ2_XS file is
still on disk (the 2026-11-05 cleanup deleted every Flash-Next set, so a ~68 GB download may be required);
then 262K int8, `--vram-reserve-mib 3072`, `undeclared_tool_calls: "call"`, the 2026-10-30 prompts, a serving
run of more than 10 minutes ([#6392](https://github.com/Niko1221/Strata/issues/6392)), the coding suite against
the 27B, and finally the abliteration check (refusal prompts, because a control vector that is not applied
silently gives the original model). Because v0.2.16 replaced the matrix kernels and early reports had gfx1100
cold prefill slower ([#6067](https://github.com/Niko1221/Strata/issues/6067)), the arm compares against the
v0.2.8 numbers above, not against v0.2.11.

Status 2026-11-22: F0 is done and the arm ran; it is below the speed floor and storage-bound, so the rest of the
list (240K, retrieval, coding suite, refusal check) was not run — see the next section.

## 2026-11-22: SC117 on v0.2.19, measured below the floor

Measurement and full record: [`results/20261122-strata-0219-sc117/`](../../results/20261122-strata-0219-sc117/README.md).

- **Install, and the disk rule it settled**: v0.2.19's mapped mode writes one `experts.bin` of the whole expert arena
  (`arena_gb + 1` = 36.5 GB for `IQ2_XS`; 35.45 GB written here, 33.02 GiB), and the first session had only 21.96 GB
  free on `/home`, so setup refused (`not enough free disk space for the low-RAM copy of the experts in
  …/Strata-data/packs/iq2_xs: it needs about 36 GB and 22 GB are free there.`). The workaround used then: with the set on the rotational HDD and `--gguf-dir` pointing there, setup wrote the pack to
  the NVMe and exited 0. It left shard 1 on the HDD, which made the numbers below a measure of the HDD; the rule since
  2026-11-23 is every file on the NVMe ([SOP](../sop/strata.md)).
- **Two sessions, one finding each**:
  - Without `GPU_PINNED_MIN_XFER_SIZE=1048576` the engine died on the first long answer:
    `Unrecoverable native verification failure: verify: timed out at layer 28; its GPU waits were released but the GPU
    did not finish within 5 s (#267)` (exit `-15`, next request `HTTP 503`). 0.1.65's "zero environment variables
    needed" does not hold here in mapped mode; the 2026-10-30 ROCclr workaround is still required.
  - With it, 4/4 requests finished: **5.8 / 6.6 / 9.8 tok/s decode** on empty-context requests (800-token cap,
    temperature 0, 86-92% expert-cache hit) and **324.2 tok/s prefill + 12.8 tok/s decode at a 69,698-token prompt**.
    All four hit `finish_reason: length` while still thinking.
- **Why that is 5-10x under v0.2.8's 59-65 tok/s, from the engine's own lines**: `prefill plan inputs: 33.0 GiB
  experts, 12.7 GiB in the GPU caches, 0.0 GiB RAM copy, file tier 20.3 GiB; 14.8 GiB available for the page cache;
  drive 0.15 GB/s (sda is a rotational disk)`; every request reports `page cache held 0.0 MB at the read` and
  39.0-191.2 GB read from storage (298,105 major faults on the 69.7K prompt), with 13-15 GiB in zram and 0.4-4.0M
  `pswpin` pages per request. The dense `--native` shard is still on the HDD and the engine prices the whole drive from
  it; mapped mode keeps no RAM copy, so the 20.3 GiB file tier never fits 14.8-18.7 GiB of page cache.
- **Verdict**: rejected on speed against the 15 tok/s floor; no `[strata.*]` table, no harness wiring. The run says
  nothing about 0.1.65's kernels — it measures the storage path. To make a kernel A/B meaningful the dense shard must
  be on the NVMe (41 GB) and the file tier must fit the page cache (a resident copy needs 18-20 GiB, which does not
  coexist with the desktop on 31 GiB).
- **Not run**: 240K fill, 240K retrieval, the coding suite against the 27B (6/6 baseline), the abliteration refusal
  check.
- **History (kept)**: the first session's block was the disk check above; the all-in-RAM alternative installed but
  could not serve (36 GB of experts on 31.25 GiB) and its config was removed. `scripts/strata.py update` still calls
  the `update.sh` that v0.2.19 deleted, and `local.linux.toml`'s `strata_dir` still points above `terminal/`; both are
  listed as open follow-ups in [the update section](#update-strata).

---

Merged from `docs/models/strata-tuning-gfx1100.md` on 2026-12-09; that live path is now a stub.

How Strata (Niko1221/Strata) places a Qwen3.8-Flash-Next set on an RX 7900 XTX (24 GB) with 32 GB of RAM, and the
switches that matter, read from the v0.2.11 source (`v0.2.11-3-g9f7d977d`, engine 0.1.57) on 2026-11-05 and rechecked
against `main` `146df3c4` (v0.2.12, engine 0.1.58) on 2026-11-07. Model history
and measurements: [`strata-qwen-flash-next.md`](../models/strata-qwen-flash-next.md); procedure: [`../sop/strata.md`](../sop/strata.md).

Evidence labels: **source-checked** (read in the Strata source at the cited line, not run here), **community-measured**
(a third party's run, cited), **measured here** (a result folder in this repo). Paths are relative to the Strata clone. Line numbers come from a read-only review; `generate.cpp:813, 1044-1050, 2459, 3735-3743`, `drafting.py:47, 228-238`, `memory.hpp:59-72` (v0.2.12), `expert_source.hpp:726`, `setup.py:486-508` and `AMD_HIP.md:772-774` were re-read for this page.

## Current conclusion

- **Fit first.** Decode speed is set by whether the experts the GPU cache does not hold fit in RAM. Read it from the start
  log's `prefill plan inputs` line: `experts - GPU caches` must be at most `RAM copy + page cache`. When it does not fit,
  every token waits on the NVMe: Unsloth UD-IQ2_XS left ~28 GiB off the GPU against ~20.5 GiB of room and decoded
  5.7-10.8 tok/s (measured here, [results](../../results/20261105-strata-unsloth-ud-iq2xs/README.md)); the ISTA IQ2_XS
  (33 GiB of experts) fit and decoded 59-65 (measured here, 2026-10-30).
- **gfx1100 runs without the decode push.** The route tail skip and the measured PCIe share are on for CUDA and gfx12
  only: "every other AMD part (gfx11, gfx906, ...) keeps its earlier behaviour" (`src/program/generate.cpp:2459`,
  source-checked). gfx1100 has no architecture defaults at all (`src/core/arch_defaults.cpp`).
- **A tuned 7900 XTX box gets ~45% more.** Same card, 30 GB DDR5, CachyOS, ROCm 7.2.4, ISTA IQ2_XS, Strata 0.1.45: chat
  decode 59.8 -> 87.3 tok/s (code 117-123), agent 75.5 -> 99.7, 4K prompt 339 -> 802 tok/s, "from the configuration changes ... not from
  a newer engine" ([PR #3665](https://github.com/Niko1221/Strata/pull/3665), community-measured; closed unmerged
  2026-10-29, the maintainer moves such results to a future website). Its 59.8 default
  matches ours, so our earlier numbers were the gfx1100 defaults, not a broken setup. Recipe below.
- **The drafter barely changes memory.** MTP takes 1082 MiB of VRAM, DFlash2 890 (715 with the Q4_0 selector pack)
  (`strata_control/drafting.py:47`, source-checked); the ~5 GB MTP figure is the download. DFlash2 on gfx1100 is
  "untested" upstream (`drafting.py:96`).
- **The hipBLASLt table is prompt-only in the code.** It is read in `src/prefill/gemm.cu` (`Gemm::bf16`/`Gemm::f16`)
  and nowhere in `src/core` (decode/verify) (source-checked). The 2026-10-30 "decode -16-25% with the table" result needs
  a re-check; PR #3665 runs with `gfx1100-hipblaslt-100202.txt` on.
- **Direct (unbuffered) expert reads need a fast drive**: the engine picks them only at 4 GB/s or more, when the page
  cache holds under half of the read set, and when direct is 1.3x (under 30% held) or 1.5x faster than cached
  (`include/strata/platform/memory.hpp:59-72` in v0.2.12, source-checked). The PCIe 3 drive here reads 1.18 GB/s direct, so the
  page cache stays; `STRATA_UNBUFFERED_LOAD=1` forces direct but turns io prefetch off (`src/core/expert_source.cpp:1160`).

## How the expert tiers work

| Tier | What decides its size | Evidence |
|---|---|---|
| GPU expert cache | `--expert-cache auto`: VRAM left after dense weights, KV, drafter and `--vram-reserve-mib` (default 700), filled in expert-profile order | `generate.cpp:797`; `include/strata/core/expert_source.hpp:746-751` |
| Resident RAM copy (page-locked) | `--resident-budget-gib N`, clipped to `available - headroom - 0.25 GiB`; headroom `STRATA_RESIDENT_HEADROOM_GIB` (default 4) | `generate.cpp:3735-3743`; `expert_source.cpp:3584-3593` |
| File tier | the rest: `experts.bin` mapped, or (Unsloth sets without `experts.bin`) the GGUF shards read in place, three role slices per expert | `expert_source.hpp:726`; `expert_source.cpp:1698-1771` |
| Page cache | whatever RAM is left; Strata reads the file tier through it unless direct reads win (above) | `memory.hpp:59-72` (v0.2.12) |

Setup's rules on 31 GiB of RAM (`setup.py`, source-checked): every Unsloth v3.1 set gets the 8 GiB budget mode
(`budget = round(RAM) - 24 - KV`, minimum 8; full RAM copy only when RAM >= experts + 16 GiB, `setup.py:3650-3686`).
ISTA sets need RAM >= shard-1 experts + ~10 GB to load fully; below that setup maps them (low-RAM mode). Shard-1
experts: Q2_0 34 GB, IQ2_XS 35.5, IQ3_XXS 43, IQ3_S 50, Coder 23; "A 32 GB PC with a 24 GB GPU runs Q2_0, IQ2_XS and the
Coder this way" (`docs/MODELS.md:122-141`, v0.2.12, source-checked).
Expert sizes setup uses (`arena_gb`, GB; UD-IQ2_XS 42.3 GB = the engine's 39.4 GiB): UD-IQ1_M 34.8, UD-Q2_0 37.4, UD-IQ2_XS 42.3, UD-Q2_K_XL 46.0, UD-IQ3_XXS 50.3
(`setup.py:486-508`). With 64 GB, UD-IQ2_XS and smaller would fit in RAM entirely.

## The PR #3665 recipe (community-measured on a 7900 XTX, 30 GB)

Command line: `--expert-cache auto --prefill 4096 --spec 4 --spec-min-p 0.5 --mtp ... --max-context 65536 --kv int8
--resident-experts --vram-reserve-mib 3072 --pcie-frac 0 --pool-tasks 96 --adapt-swaps 0`. Each switch was measured by
its author with alternating A/B runs of 6 greedy prompts:

| Switch (gfx1100 default: off) | Effect there | Output change |
|---|---|---|
| `STRATA_ROUTE_TAIL_SKIP=7` (skip missed experts of rank >= 7 in verify windows) | decode +15% (84.1 -> 96.9) | **yes**: KL 0.036, top-1 93.95% (CUDA reports 0.003-0.006; larger here because half the experts are off the GPU) |
| `STRATA_FUSE_WAIT=1 FUSE_HITS=1 QFUSE_HC=1 GR_NORM_FAST=1 MTP_HIP_PRIO=1` (gfx12 decode set) | decode +3% mean / +4.5% median | no (same drafts accepted) |
| `STRATA_HC_Q8=1` | decode +2-4 tok/s | slight: KL 0.0018 |
| `STRATA_GDN_HEAD=1 GDN_PP=2 GDN_CONVL2=1 GDN_NOY=1 CVEC_FUSE=1 TOPK_REG_MIN_BLOCKS=4096` (gfx12/gfx1151 prompt set) | prompt +1.9% at 16K/32K | no |
| `STRATA_VERIFY_COHERENT=1 STRATA_DOORBELL_STORE=1` | stability: without either, 32K-56K prompts stalled under memory pressure | no |
| `--pcie-frac 0 --adapt-swaps 0` | stability: a PCIe share above 0 and adaptive swaps hung the GPU under memory pressure | — |

Also in its environment: `STRATA_HIP_WMMA=1 STRATA_SELECT_WMMA=1 STRATA_HIPBLASLT_TUNING=gfx1100-hipblaslt-100202.txt
STRATA_RESIDENT_PIN=0 STRATA_TSUM=1`, plus local engine patches (a gfx1100 defaults table). Its context is 64K, which
leaves about 2.6 GiB more VRAM for experts than 262K int8 (KV below).

## Other switches worth an arm

| Switch | Default here | Expected effect | Evidence |
|---|---|---|---|
| `--kv-resident 32768` (KV streaming) | off (setup wants ~53 GB RAM) | frees ~2.6 GiB VRAM at 262K int8 for experts; costs ~13.7 KB of pinned RAM per token | `generate.cpp:1048-1050`; `setup.py:6426-6455` (source-checked) |
| KV bytes per QSA layer per token | int8 | int8 1,056; k8v4 816; q4_0 576 (262K, 12 layers: 3.00 / 2.39 / 1.69 GiB); q4_0 +8-12% perplexity on long documents | `setup.py:273`; `DETAILS.md:234` (source-checked) |
| `--prefill auto:16384` / `auto:32768` | auto caps at 8192 off gfx12/NVIDIA | fewer passes over the streamed experts per long prompt; `auto:32768` +23% at 74K on a 7900 XTX with 50 GB RAM (v0.1.40.2) | `generate.cpp:813-816`; `AMD_HIP.md:774` |
| `STRATA_SCORES_THREAD=1` | off | long prompts +10-13% at ~131K, +22% at 240K (one 7900 XTX) | `AMD_HIP.md:351-365` |
| `--draft-conf` / `--spec` with DFlash2 | Auto: `--spec 6 --draft-conf 0.7` (by GPU slots: >=12000 0.35, >=7500 0.5, >=3000 0.7, else 0.8) | window length vs. verify cost; set in `user_args` so Auto keeps it | `drafting.py:217, 231, 835-838` |
| `drafting` key in the run config | auto (DFlash2 where the pack exists) | `mtp` / `dflash2` / `off`; a start never downloads the DFlash2 pack (`strata drafting fetch`) | `drafting.py:657-699`; `serve/server.py:3781` |
| `--expert-profile-save` / `tools/make_profile.py` | shipped `data/expert-profile.bin` | a profile learned from our own traffic orders the GPU and RAM tiers | `expert_source.hpp:746-751` |
| `STRATA_RAM_ADAPT=1`, `STRATA_ADAPT_OVERLAP_RESIDENT=1` | off | the RAM copy follows the conversation; needs the resident mode | `generate.cpp:18705-18720, 12689` |
| `STRATA_ROUTE_PRIOR` | 0 everywhere since 2026-10-29 | biases routing to resident experts; repetitions in long sessions | `include/strata/core/sm120_series.hpp:75-80` (last resort) |
| `GPU_PINNED_MIN_XFER_SIZE=1048576` | ours | fixed the 2026-10-30 mapped-mode stalls; no decode effect expected in resident mode. The engine sets `1000000` itself only under `STRATA_ARENA_MMAP=1`; an explicit value wins | `generate.cpp:3317-3321` (v0.2.12); `TROUBLESHOOTING.md:345` |
| `--ram-keep-gib W` / `STRATA_RAM_KEEP_GIB` | 0 | RAM left free for desktop apps (browser): the arena is used only if W GiB stay available after it, and the RAM copy that replaces it, and the explicit modes (`--resident-budget-gib`, `--resident-experts`), leave `max(W, 4 GiB headroom)` free. The app's "Leave 20% for my work" passes 5-8 | `DETAILS.md:755-764` (present in v0.2.11, unmeasured here) |
| `undeclared_tool_calls: "call"` (run config, outside `args`) / `STRATA_UNDECLARED_TOOL_CALLS=call` | `"text"` (v0.2.12) | a well-formed call of an undeclared tool comes back as a tool call, so the client can answer with the real tool names; the 2026-10-31 IQ2_XS coding-suite failures ended on such calls returned as text | `DETAILS.md:495` (v0.2.12); [IQ2_XS quality](../../results/20261030-strata-iq2xs-quality/README.md) |

## KV cache as a speed lever

Strata gives the GPU expert cache whatever VRAM is left, so the KV competes with experts, not with the desktop. Until
2026-11-05 this repo ran `--kv int8` at 262K fully in VRAM (setup's choice) and never measured the KV as a speed lever.

| Option at 262K | KV in VRAM | VRAM gained for experts | Cost |
|---|---:|---:|---|
| `int8` (used so far) | 3.00 GiB | — | reference |
| `k8v4` | 2.39 GiB | +0.6 GiB (~320 slots at 1.95 MiB) | exact int8 K, rotated Q4_0 V; prompts 2-5% slower (`DETAILS.md:234-235`); unmeasured here. The 2026-10-15 Coder trial reported "k8v4 OOM-killed the desktop on 31 GiB RAM" without isolating the cause |
| `q4_0` | 1.69 GiB | +1.3 GiB | +8-12% perplexity on long documents: not for coding |
| `--kv-resident 32768` | 0.39 GiB | +2.6 GiB | ~3.4 GiB of pinned RAM (13.7 KB per token): it moves capacity from RAM to VRAM and shrinks GPU+RAM by ~0.8 GiB, so it cannot rescue a set that does not fit; it helps only if a GPU hit is worth more than a RAM hit (likely, since a RAM hit still crosses PCIe; inference) |

Context also buys VRAM: PR #3665 ran 64K int8 (0.75 GiB of KV), about 2.25 GiB (~1,150 slots) more expert cache than
262K, part of its gap to our numbers. The user's floor is above 128K, so the KV mode and streaming are the levers here.

## Next round (when a new set or engine ships)

0. Context floor: more than 128K (user, 2026-11-05: "128k es poco"); 262K is the target, so free VRAM with
   `--kv-resident`, not with a shorter context. UD-Q2_0 (34.8 GiB of experts) fits only that way, unmeasured.
1. Pick a set whose experts fit: today the ISTA Q2_0 (34 GB of shard-1 experts, the smallest full-expert ISTA set),
   UD-IQ1_M (setup 34.8 GB, ~32.4 GiB; same table file as UD-IQ2_XS, sha `05716382`) or the ISTA IQ2_XS; check
   `prefill plan inputs` on the first start. Update to v0.2.12 or newer first (tool-call parser fixes). For agent use
   no 2-bit set has an agentic evaluation; the field evidence puts the floor at IQ3_S
   ([SOURCES-community.md](../SOURCES-community.md#flash-next-low-bit-quants-for-agents-2026-11-07)).
2. Base run on stock settings, then the PR #3665 lossless sets one at a time (gfx12 decode set, `HC_Q8`, prompt set,
   `VERIFY_COHERENT`/`DOORBELL_STORE`, hipBLASLt table on), then the KV arms at 262K: `k8v4` vs. `int8`, and `--kv-resident 32768` vs. all in VRAM (watch `MemAvailable`).
3. DFlash2 vs. MTP vs. off on the winner (`drafting` key), then `--draft-conf` 0.35 / 0.7 / 0.8.
4. `STRATA_ROUTE_TAIL_SKIP=7` last and only with the coding suite, because it changes answers. Run the coding suite
   with `undeclared_tool_calls: "call"`, and `--ram-keep-gib` set to the browser's RAM when one stays open.
5. Same session, same desktop state, warm-up discarded; record the slot count and `VRAM free` line of every arm.

---

Merged from `docs/sop/strata.md` on 2026-12-09; that live path is now a stub. `scripts/strata.py` and
`bench/strata_longctx_quality.py` were deleted with the engine, so the commands below are history, not a
procedure.

## SOP: Strata with Qwen3.8-Flash-Next

Run [Strata](https://github.com/Niko1221/Strata) with a Qwen3.8-Flash-Next GGUF as a second engine next to the
llama.cpp setups, on the same port. Strata runs this MoE model on one 24 GB card by streaming experts from host RAM
and SSD, and upstream publishes many quants plus its own recommended settings: start from its latest
[release](https://github.com/Niko1221/Strata/releases) and quant list before installing — this folder only records
what worked and what did not on one 32 GiB host. **State (2026-11-23): the clone is at v0.2.19 with engine 0.1.65
built; no set is installed. The abliterated SC117 IQ2_XS set was installed and measured on 2026-11-22 (5.8-12.8 tok/s)
with its dense shard on the HDD, so that number measures the HDD, not Strata; the pack was then removed and the GGUF
set is kept on the HDD. Copy it to the NVMe (about 104 GB, see the placement rule below) before installing or
measuring it again.** Full record: [`../../results/20261122-strata-0219-sc117/`](../../results/20261122-strata-0219-sc117/README.md).
**Free disk is the first gate, before RAM or VRAM** (the pack alone is 36.5 GB for IQ2_XS); the rest of the steps below
are unchanged. Background, upstream claims and measurements:
[`../models/strata-qwen-flash-next.md`](../models/strata-qwen-flash-next.md). Settings this repo tracks:
`[strata.*]` in [`../../models.toml`](../../models.toml) (none today), applied with `scripts/strata.py`.

Only one engine serves `:8080` at a time: Strata and `llama-server` both need nearly all of the 24 GB VRAM.

## Layout

| What | Where (example) | Size |
|---|---|---|
| Strata clone (tracks upstream `main`; never edit tracked files, the update refuses to pull over them). Since **v0.2.19** the runnable tree is `<strata_dir>/terminal/` (`setup.py`, `engine/`, `data/`, `.venv`) and `update.sh` is gone | `<strata_dir>` (`local.toml`) | ~0.7 GB + engine (1.1 GB after a source build) |
| Model shards (must be on NVMe; an HDD stalls, upstream #605) | `<models_root>/Qwen3.8-Flash-Next-<size>/` | 68-76 GB per Unsloth set (one shard is the shared 28.8 GB n-gram table) |
| Pack: the converted non-expert weights (`dense.bin` 1.54 GB); ISTA sets add `experts.bin` = `arena_gb + 1` (36.5 GB for IQ2_XS, 33.02 GiB measured 2026-10-30); Unsloth sets keep their experts in the shards | `<strata_data>/packs/<model>/` (setup default: next to the clone) | 1.5-36.5 GB |
| MTP layer and DFlash2 drafter | `<strata_data>/mtp/`, `<strata_data>/dflash2/` | ~5 GB / 800 MiB of VRAM |
| Run config written by setup | `<strata_dir>/terminal/strata-<model>.json` since v0.2.19 (`<strata_dir>/` before it), start script `run-<model>.sh`, log `strata-<model>.log` | — |
| Backups made by `scripts/strata.py update` | `<strata_dir>/../strata-backups/<version>-<time>/` | small |

`<strata_data>/mtp/tensors` (4.9 GB) is the source of the MTP layer; setup verifies it, so keep it when the model
stays. Everything under `<strata_data>` was deleted on 2026-11-05, so the next install rebuilds it. A **start never
downloads the DFlash2 drafter** (`serve/server.py`): run `.venv/bin/python strata.py drafting fetch --mode dflash2`
from the clone first, or the server falls back to MTP (or to no drafter when neither file is there).
`local.toml` needs `strata_dir = "<strata_dir>"` (see `local.example.toml`).

## Install a model

```bash
git clone https://github.com/Niko1221/Strata ~/IA/Motores/Strata && cd ~/IA/Motores/Strata
./setup.sh --check --backend hip       # GPU/RAM/CPU check, lists what fits
./setup.sh --setup --family qwen --model UD-IQ2_XS --gguf-dir <dir with the set's shards> \
  --backend hip --vision no --no-browser --yes --no-start --context 262144 --kv int8 --vram-reserve-mib 3072
python3 scripts/strata.py apply        # from this repo: the tracked settings into the run config
```

Setup compiles the engine for gfx1100 against the system ROCm in `/opt/rocm` (10-20 min, once), builds the pack and
the MTP layer, and writes the run config. A source checkout with `terminal/build-hip` **always compiles**; the
ready-made package is for the Terminal install (`strata update --check` names it: 0.1.65
`linux-x86_64-hip-rx7900`, 271 MB). `./setup.sh --check --backend hip` lists what fits and what does not, but its
RAM arithmetic is optimistic: it counts a resident mode the engine may then find unfittable (2026-10-30) and it
does not subtract `--vram-reserve-mib`.

**Every Strata file lives on the NVMe, never on the HDD (2026-11-23).** Copy the whole GGUF set (every shard), the pack
(`packs/<model>/`, `experts.bin` included) and the MTP layer to the NVMe before setup, and only then run, measure or
judge it. Setup can build the pack from a `--gguf-dir` on a rotational HDD, but the run then still reads that drive:
the n-gram table's shard (shard 2) is read at random, a few rows per token (`--ple-io direct`), and a dense shard left
there (`--native`) makes the engine price its drive at that speed. The 2026-11-22 SC117 run read shard 1 from the HDD:
the engine priced the drive at 0.15 GB/s and decoded 5.8-12.8 tok/s, a number of the HDD, not of Strata. If the NVMe
lacks the space, free it first; do not install or measure from the HDD. The SC117 IQ2_XS set needs about 104 GB
(shards 39.7 + 28.8 GB, `experts.bin` about 36 GB).

**Check the disk before anything else (2026-11-22).** In the low-RAM mode setup writes one `experts.bin` of the
whole expert arena into `<strata_data>/packs/<model>/`, sized `MODELS[model]["arena_gb"] + 1` (36.5 GB for IQ2_XS,
43.9 for IQ3_XXS, 24.4 for the Coder) on the model's own drive, and refuses before writing anything with `not
enough free disk space for the low-RAM copy of the experts in <pack>: it needs about N GB and M GB are free there.`
The alternative it prints ("run without the copy") is every expert in RAM, which IQ2_XS cannot do on 31 GiB. Read
`arena_gb` from `terminal/setup.py`'s `MODELS` and require `arena_gb + 1 + 5` GB free.

**Some sets have no `experts.bin`.** For Unsloth Dynamic v3.1 sets setup says `--low-ram mmap does not apply to
<set>: it always reads part of its experts from the files` and writes no pack of experts: the engine reads them in
place from the GGUF shards (`experts via mmap (--mmap-experts; the GGUF shards in place, no experts.bin)`). Every
shard must then stay on the NVMe for the model to run at all, and the disk cost is the download alone
(2026-11-05, [`results/20261105-strata-unsloth-ud-iq2xs/`](../../results/20261105-strata-unsloth-ud-iq2xs/README.md)).

Setup downloads model files at its own pinned revision and SHA-256. To run a newer file than the pin (e.g. the
2026-10-19 Coder shard 1; re-pin in upstream [PR #3445](https://github.com/Niko1221/Strata/pull/3445)), download
it yourself, compare `sha256sum` with the LFS hash on Hugging Face, and pass its folder with `--gguf-dir`: those
files only get a whole-file check, so an unmodified `setup.py` accepts them (verified 2026-10-24). Never edit the
clone's tracked files; `update.sh` refuses to pull over them.

Setup keeps `user_args`, `env` and `sampling` when it rewrites the run config (verified 2026-10-24); it may
reorder `args`. It also copies the current `user_args` into `args`, so an option later removed from `user_args`
stays in `args` until deleted by hand (seen 2026-10-30 with `--resident-budget-gib`): after every `./setup.sh` run,
compare `args` with what you intend and check the live command line with `pgrep -af engine/strata`.

Setup builds the engine only when its source hash changes. Installing a library afterwards (e.g. `pacman -S
hipblaslt`) does not trigger a rebuild, and CMake keeps `hipblaslt_DIR-NOTFOUND` in
`terminal/build-hip/CMakeCache.txt`: setup still writes `STRATA_HIPBLASLT_TUNING` into `env`, but an engine without
hipBLASLt ignores it. Check with `ldd terminal/engine/strata | grep hipblaslt` (verified 2026-10-30).

**The engine links the system `libamdhip64` (2026-11-22).** A source build records `"lib_dirs": ["/opt/rocm/lib"]`
in `terminal/engine/BUILD.json`, and `ldd terminal/engine/strata` resolves `libamdhip64.so.7` to `/opt/rocm/lib`,
i.e. CachyOS's 10.1 build, not a bundled TheRock runtime. Put Arch's library into `terminal/engine/` before the
first start, exactly as for the `kvmix` engines (owner: [`install.md`](../sop/install.md#known-errors)).

**AMD stall with experts read from host memory (`GPU_PINNED_MIN_XFER_SIZE`).** ROCclr copies a pageable source of
1 MiB or more by locking its pages as a GPU userptr; expert blobs are 1.1-1.5 MB. When the kernel reclaims those
pages (page cache of `experts.bin`, or a pageable RAM copy under zram swap), the GPU queues are suspended
(`journalctl -k`: `svm_range_restore_work` -> `filemap_fault`, `page allocation stall`) and the engine's watchdog
kills a long prompt ("no progress for 60 s"). Upstream documents it (Strata `docs/AMD_HIP.md`, "Linux: verify
timeouts while the kernel reclaims host memory") and the engine sets the fix itself only with
`STRATA_ARENA_MMAP=1`. Set `GPU_PINNED_MIN_XFER_SIZE = "1048576"` in the model's `env`. On 2026-10-30, without it, a
121,709-token prompt stalled in all three memory modes (resident 18.53 GiB, resident 14 GiB, mapped); with it, mapped
mode passed 120K four times and 240K once with no stall (transient order-0 `page allocation failure` lines appeared
twice, without a stall). This host runs `vm.swappiness=150` with zram, which pushes anonymous memory out early.
Status: validated for IQ2_XS in mapped mode; the resident mode with the fix is untested
([`results/20261030-strata-iq2xs-baseline/`](../../results/20261030-strata-iq2xs-baseline/README.md)).

**Capacity first on 32 GB.** The experts the GPU does not hold must fit the host room beside the engine; when they
do not, every request streams the difference from the shards and decode drops to single-digit tok/s. Read it from the
start log: `prefill plan inputs: N GiB experts, M GiB in the GPU caches, K GiB RAM copy ..., file tier F GiB`, then
`prefill plan: ... about X GB read from the drive per 32768-token prompt`. An F above ~1 GiB is a warning, not a
detail: the ISTA IQ2_XS (33.02 GiB of experts) reached F 2.1 GiB and 59-65 tok/s on this host; Unsloth UD-IQ2_XS
(39.4 GiB) could not get below 11.5 GiB and decoded at 8.2-10.8 tok/s
([results](../../results/20261105-strata-unsloth-ud-iq2xs/README.md)).

Keep the hipBLASLt table off: on gfx1100 it makes prefill faster but decode at depth 16-25% slower
([IQ2_XS results](../../results/20261030-strata-iq2xs-baseline/README.md)). Once the engine links hipBLASLt, setup's
`STRATA_HIPBLASLT_TUNING` path loads the table whatever `STRATA_HIPBLASLT_TABLE` says, so a `[strata.<model>]` `env`
sets the path to `""` and the switch to `off`. The local `build-hip` now finds hipBLASLt, so the next rebuild links it.

Residual memory pressure (2026-10-30, `journalctl -k`): 17 order-0 `page allocation failure` lines (mode
`GFP_KERNEL|__GFP_HIGH|__GFP_NOMEMALLOC`, from plasmashell, kswapd0 and the engine's pool threads), 14 of them during
the stalled arms and 3 with the fix (no stall); zone Normal fell to 3-29 MiB free against a 60 MiB `min`, with
`vm.min_free_kbytes=67584` and `vm.watermark_scale_factor=10`. Candidate, not tested: make kswapd reclaim earlier with
`vm.watermark_scale_factor=125` and `vm.min_free_kbytes=262144` in `/etc/sysctl.d/` (needs sudo, reserves ~0.6 GiB
more), and/or cap `--conversation-cache-mib` (mapped mode sizes it at 8192 MiB of anonymous memory). That zram is the
allocating side is an inference from the flags.

Why these values: `--kv` offers `int8|q4_0|k8v4`; int8 is the 8-bit one. Shrinking the KV does not free VRAM
for the desktop in Strata, because the expert cache takes whatever is left; only `--vram-reserve-mib` keeps VRAM
free. The same rule makes a smaller KV a speed lever: every MiB it saves becomes expert slots (KV arms:
[`../models/strata-tuning-gfx1100.md`](../models/strata-tuning-gfx1100.md#kv-cache-as-a-speed-lever)). 3072
leaves ~1.4 GiB of the card free while loaded, enough for the desktop to open apps without the driver pushing
GPU memory into RAM (without it a Slack launch ended the KDE session). The cost is ~2.3 GiB more experts in RAM.

## Tracked settings

`models.toml` `[strata.<model>]` holds what this repo decided for each installed model; `scripts/strata.py
apply` writes it into `<clone>/<config>`: each key replaces the run config's, `env` is merged with setup's.
`user_args` is Strata's own list of hand-set engine options: every setup run and start re-applies it on top of
the `args` setup generates, so it survives updates. Change a setting in `models.toml`, never only in the JSON.

```bash
python3 scripts/strata.py status            # local vs. upstream version, server state, drift (exit 1 = drift)
python3 scripts/strata.py apply --dry-run   # what apply would change
```

## Start and stop

A small wrapper (machine-local, not in this repo) does start/stop: `qwen-flash start` starts it, `qwen-flash
stop` stops it, and `qwen-flash start --force` skips its pre-start checks (the options come with the subcommand, not
before it). Its logic, so it can be rebuilt:

1. Refuse to start when `/tmp` is a tmpfs holding more than 2 GiB, and list its biggest files (never delete
   them). tmpfs files live in RAM until deleted; 8 GiB of test renders there fed an idle OOM.
2. Stop a `llama-server` on `:8080` if one runs (`ia` uses the same port).
3. Refuse to start below a `MemAvailable` floor sized from the model's RAM copy plus the 6 GiB headroom (21 GiB
   for the Coder's 15.03 GiB at 262K) and list the biggest processes; `--force` overrides both checks. Below it the
   engine cuts the copy and reads the rest from the SSD, and a long prompt once OOM-killed the desktop.
4. Start `run-${QWEN_FLASH_MODEL}.sh` detached (log `strata-<model>.log`; the server's own output goes to
   `strata-<model>.log.server.out`, which is where prompt progress, silence kills and engine exit codes appear) and
   poll `http://127.0.0.1:8080/v1/models` until it answers (~35-60 s). Its built-in default model name still says
   `iq2_xs`, which was deleted on 2026-11-05: set `QWEN_FLASH_MODEL=<model>` or the script is not found.
5. Stop: `SIGTERM` to `serve/server.py`, which also ends the `engine/strata` child; `SIGKILL` after 30 s.

## Update Strata

```bash
qwen-flash stop
python3 scripts/strata.py status            # how far behind; skip the update if 0 commits
python3 scripts/strata.py update            # backup, ./setup.sh --update, re-apply models.toml, print config changes
qwen-flash && curl -s localhost:8080/v1/models
```

**v0.2.19 layout (2026-11-22).** `update.sh` was deleted and the runnable tree moved into `terminal/`
(`strata-*.json`, `run-*.sh`, `engine/`, `serve/server.py`). `local.toml`'s `strata_dir` stays the clone root (the
git checkout); `scripts/strata.py` reads and writes the run configs in `terminal/` when the clone has it, and
`update` runs `./setup.sh --update` (pull, engine install or compile, Python packages, saved settings). v0.2.18 and
v0.2.19 have no `docs/release-notes-*.md`, so read their notes on the GitHub release page.

`update` refuses while Strata runs or when the clone's git revision cannot be read, backs up every `strata-*.json`
and `run-*.sh`, runs `./setup.sh --update` (model files untouched), prints what the update changed in each run
config, then re-applies `models.toml`. Arguments after `--` go to `setup.sh`.

After an update, before trusting it:

1. Read the release notes since the old version (`<clone>/docs/release-notes-<version>.md`, one per release):
   new flags, changed defaults, pins of the model files you use.
2. Start it; the log must show `resident RAM mode: ... GiB of experts in RAM`, no `stall report`.
3. A short request answers with `finish_reason: stop`; for a speed check run the result folder's
   `strata_bench.py` at ~120K (compare with the last result in the owner doc, same desktop state).
4. Record the version in the owner doc; if a number moved, a result folder (`docs/STYLE.md` §8).

Rollback: `git -C <clone> checkout <old tag>`, `./setup.sh --update` (rebuilds the engine), copy the backed-up
JSON back.

## Add another Strata model

1. Read the model's card (sampling, context, thinking) and Strata's `docs/MODELS.md` (RAM + VRAM tier, fit).
2. Install it with setup as above (`--family`/`--model` from `./setup.sh --help`; `--gguf-dir` if you have the
   files), then fetch the drafter: `.venv/bin/python strata.py drafting fetch --mode dflash2` — a start never
   downloads it, and setup's written `--spec 4 --mtp` is not what the engine gets either (the server picks the
   drafter at start, `serve/server.py` `drafting.apply`; DFlash2 is Auto on gfx1100 since v0.2.10).
3. Add a `[strata.<model>]` table to `models.toml` with `config = "strata-<model>.json"`, the card's sampling and
   the engine options this repo decides (context, KV, VRAM reserve) as `user_args`, so a change of setup's
   defaults cannot move them; run `scripts/strata.py apply`.
4. Measure (speed at depth, retrieval with `bench/strata_longctx_quality.py`, the coding suite) before wiring a
   harness to it.

## Harness

Strata speaks the OpenAI API at `http://127.0.0.1:8080/v1` (any model name, any key) plus `/v1/messages`
and `/v1/responses`. Wire it as a second provider `local-flash-262k` (contextWindow 262144) on `:8080`, next
to `local-262k`; `python3 scripts/check-sync.py` accepts it as optional. Pick the provider that matches the
engine you started. The response carries `reasoning_content`; reasoning effort (none/low/medium/high, default
high) is honoured.

## Before you start: free RAM

Each set needs its RAM copy (`--resident-budget-gib`, or the automatic value) plus the 6 GiB headroom: the Coder
took 15.03 GiB at 262K int8 with the 3 GiB VRAM reserve, so 21 GiB of `MemAvailable`. Close Electron apps and idle
agent CLIs first; a browser can stay open if `MemAvailable` stays above that. Check the start log for
`resident RAM mode: ... GiB of experts in RAM` and, during long prompts, for `stall report` lines — and read the
`prefill plan inputs` line (file tier) before judging any speed.

16 GiB is not enough on its own (2026-10-15, [`results/20261015-strata-coder-idle-oom/`](../../results/20261015-strata-coder-idle-oom/README.md)):
the copy is sized as `MemAvailable` minus the headroom, so it grows with free RAM (9.05 GiB from 16.3 GiB
available), and the kernel OOM killer fired with no request sent. Check `/tmp` (`df -h /tmp`) and zram
(`zramctl`) too: `MemAvailable` does not count what they hold as free.
