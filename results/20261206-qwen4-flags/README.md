# Qwen4-35B-A3B stage 4 (2026-12-06): `-ub` sweep, stopped by GPU contention, not adopted

**What**: the first arm of stage 4 of the Qwen4 setup (`odd/tasks/qwen4-setup.md`, S13) is the `-ub`
sweep, ordered before MTP n by the stage-method review ([`docs/STATUS.md`](../../docs/STATUS.md) open
questions). It was **stopped in its fourth session**: a concurrent VAAPI video job was using the same
GPU for the whole sweep, so the arms measure a contended card rather than the batch size.
**Conclusion: nothing here is adoptable; the `262k` profile keeps passing neither `-b` nor `-ub`, so the
Avalon defaults stay. A clean rerun is the open question.**

## Conditions

- RX 7900 XTX, 24,560 MiB, 272 W cap, Arch `libamdhip64` 10.1, same host and `systemd-inhibit` wrapper
  as [stage 2](../20261206-qwen4-quant-gate/README.md) and [stage 3](../20261206-qwen4-kv/README.md).
- Engine and model: Avalon `fb78456b1` (`avalon-fb78456b1-linux-rocm-gfx1100`, see
  [stage 1](../20261206-qwen4-engine-screen/README.md)) and the SC117 abliterated GSQ-RCO IQ3_XXS
  default candidate, sha256 `2904df73…` ([stage 2](../20261206-qwen4-quant-gate/README.md)).
- One server at a time on `127.0.0.1:8080`; context never above 262,144; KV `q8_0`/`q8_0`; MTP n=2;
  card sampling.

## Server command

All four sessions share this flag set; only `-b`/`-ub` change (`raw/*.session.txt` records it verbatim):

```bash
llama-server -m <SC117> --host 127.0.0.1 --port 8080 -c 262144 -fa on -np 1 -ngl all \
  -ctk q8_0 -ctv q8_0 --spec-type draft-mtp --spec-draft-n-max 2 \
  --temp 1.0 --top-k 20 --min-p 0.0 -b <B> -ub <UB>
```

| Arm | `-b` / `-ub` | Session file |
|---|---|---|
| warm-up (discarded) | neither (engine defaults) | `raw/ub-contended/warmup.*` |
| ub512 | 2048 / 512 (`-b` = max(2048, ub)) | `raw/ub-contended/ub512-p1.*` |
| ub2048 | 2048 / 2048 | `raw/ub-contended/ub2048-p1.*` |
| ub4096 | 4096 / 4096 | `raw/ub-contended/ub4096-p1.*`, `ub4096-p2.*` (stopped) |

## Client command

The invocation that reproduces the labels and prompt sizes in `raw/*.speed.jsonl` (33,006 and 259,186
prompt tokens, two 256-token generations each):

```bash
python3 bench/depth_http.py 8080 --depths 26938 209951 --gen 256 --repeats 2 \
  --timing-mode timings --label <arm> --out raw/ub-contended/<arm>.speed.jsonl \
  --chars-per-token 3.4 \
  --sampling '{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
```

The session driver that launched the arm is not vendored; `raw/*.session.txt` holds the exact server
arguments, the desktop VRAM baseline and the phase result of each session.

## Results (tg / pp tok/s, median of 2; per-rep values in the logs)

| Arm | 33K tg (reps) / pp (reps) | 259K tg (reps) / pp (reps) | Peak / free VRAM | Time to `/health` |
|---|---|---|---|---|
| warm-up | 76.8 (single rep) / 1,264 | — | 21,133 / 3,427 MiB | 274 s |
| ub512 | 66.2 (53.7, 78.7) / 1,130, 1,265 | 90.7 (91.9, 89.5) / 1,492, 1,928 | 21,151 / 3,409 MiB | 215 s |
| ub2048 | 78.2 (85.3, 71.0) / 2,464, 3,034 | 100.6 (90.8, 110.3) / 2,507, 2,843 | 21,117 / 3,443 MiB | 104 s |
| ub4096 | 123.0 (125.9, 120.1) / 3,959, 4,205 | 60.6 (64.2, 57.0) / 3,678, 3,194 | 21,759 / 2,801 MiB | 58 s |

- Every rep reported `loops: 0`; MTP acceptance stayed in the 0.41-0.52 band with mean draft length
  1.80-2.05 (the `draft acceptance` lines in `raw/ub-contended/*.server.log`; `*.speed.jsonl` leaves `mtp`/`accept`
  null under `--timing-mode timings`), so the drafter was not the variable.
- `ub4096-p2` (the repeat of the arm) never reached its first phase: its server log stops after
  `load_model` and its session file has no `phase` line. The sweep was stopped there.

## Why these numbers are not adoptable

1. **The host was busy and its load changed during the sweep.** The desktop VRAM baseline read before
   each launch fell 2,036 → 1,635 → 888 → 886 MiB, and time to `/health` fell 274 → 215 → 104 → 58 s over
   the same four sessions: a VAAPI video job on the GPU, winding down. Video decode holds VRAM and takes
   compute queues, and S3/the experiment queue
   ([`docs/ENGINES-EXPERIMENTS.md`](../../docs/ENGINES-EXPERIMENTS.md)) require an idle host, with
   `pgrep ffmpeg` recorded, for exactly this reason. The later arms are also the least contended ones,
   so the arms differ in host load as well as in batch size.
2. **The arms disagree with themselves.** ub4096 decodes 123.0 tok/s at 33K and 60.6 at 259K; ub512
   decodes 66.2 at 33K and 90.7 at 259K; within one depth, ub2048's 33K reps spread 85.3 / 71.0 (-17%)
   and ub512's 259K prefill reps spread 1,492 / 1,928 (-23%).
   Clean sessions of this config keep reps within ~6% (stage 3: 103.2 / 109.2 tok/s at 259K).
3. **The baseline moved under the sweep.** Stage 3 measured the same profile (default `-b`/`-ub`) at
   116.6 / 106.2 tok/s and 2,291 / 2,118 pp at 33K / 259K. Here the default-flags warm-up read 76.8 tok/s
   and 1,264 pp at 33K, i.e. 34% and 45% below the same flags measured hours earlier, in the same session
   shape.
4. **Two variables moved at once.** Each arm changes `-b` and `-ub` together, as the arm was defined.
   Part of the prefill spread may be a real `-b` effect (ub4096 prefills 3,194-3,959 against the
   default's 2,118-2,291), but that cannot be separated from the contention with this data, and the
   profile in use sets neither flag.

The preliminary reading that motivated stopping (`-ub 4096` prefilling 4,082 tok/s at 33K against 2,749
for `-ub 2048`) is therefore a hypothesis for the rerun, not a result: the same arm's 259K decode is 40%
below `-ub 2048`'s, which no batch-size effect explains.

## What stands

- Nothing enters `models.toml`: the `262k` profile of `qwen4-sc117-avalon` still passes no `-b`/`-ub`,
  so Avalon's defaults apply, exactly as measured in stages 1-3.
- MTP `--spec-draft-n-max 2` is kept on maintainer evidence, not on this sweep: Avalon's
  [#93](https://github.com/freriadoc/Avalon/issues/93) reports n=2 ~10% faster than the engine default 4.
- The raw data stays in `raw/ub-contended/` as observed, per [`docs/STYLE.md`](../../docs/STYLE.md) §7.

## Open question (clean rerun, not started)

Sweep `-ub` at the default `-b` on an idle host: one discarded warm-up arm, then `-ub` 512 / 1024 / 2048
(4096 only if free VRAM stays above ~3 GiB at 262K: it peaked at 2,801 MiB free here) in a balanced order
(ABCCBA), `pgrep ffmpeg` and the desktop VRAM baseline recorded in a `raw/conditions.txt` before each
launch, and a step accepted only when it clears ~6-10% (the session noise floor of S3). MTP n
(1 / 2 / 3 / off) follows on a coding instruction, per the stage-method review.

## Files

- `raw/ub-contended/<arm>.session.txt` (desktop baseline, exact arguments, phase results),
  `<arm>.vram.txt` (1 Hz `mem_info_vram_used` trace), `<arm>.speed.jsonl` (client output),
  `<arm>.server.log` (complete server log).
