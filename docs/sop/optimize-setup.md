# SOP: hill-climb a setup's speed on the RX 7900 XTX

Reusable procedure for a new engine, model, quant, draft head or flag on this card: one slot
(`-np 1`), the 272 W cap and the depth you actually run, not empty context. Check
[`TRIED.md`](../TRIED.md) before proposing a lever; the measured limits live in
[`ceilings.md`](../measurements/ceilings.md).

## 1. Ceilings first

Measure the ceiling before tuning: it tells you whether the headroom is bandwidth, kernel launch or
prefill compute.

```bash
python3 scripts/gguf_bytes.py --alias <alias>        # exact tensor bytes per group
```

Write `results/<YYYYMMDD>-<topic>/raw/profiles/<alias>.json` (schema in
[`scripts/ceiling.py`](../../scripts/ceiling.py)); minimal dense profile:

```json
{"schema_version": 1, "name": "<alias>",
 "hw": {"read_bw_gbs": 902.3, "prefill_tflops": 117.2, "mfu": 1.0, "graph_dispatch_us": 2.54},
 "bytes": {"dense": 10986614784, "output": 715161600},
 "arch": {"kv_bytes_per_token": 29700, "recurrent_state_gb": 0.482, "active_params_b": 27},
 "depths": [65536]}
```

Copy `hw` from `ceilings.md` (measured inputs, never spec sheets), fill `bytes` from
`gguf_bytes.py`, and add `top_k`, `n_experts` and the loop fields only for MoE and looped models.

```bash
python3 scripts/ceiling.py results/<YYYYMMDD>-<topic>/raw/profiles/*.json
```

Read it against [`ceilings.md`](../measurements/ceilings.md). The `[conservative, optimistic]` range
only spans byte-model assumptions (loop re-reads from VRAM vs. from cache), not launch overhead: an
actual rate far below both ends means compute or per-kernel overhead is the headroom; whether
launches bind is the separate `dispatch_floor_ms` / `dispatch_bound` check (needs `kernels_per_step`).

## 2. Lever order

Cheapest and most reversible first; every lever gets its own A-B-A (part 3).

1. **Engine and backend.** Newest release of the engine first
   ([`upstream-watch.md`](upstream-watch.md), [`update-engine.md`](update-engine.md)); pick the
   backend by measurement ([`measure-backend.md`](measure-backend.md)).
2. **Graphs and the GPU sampler.** Confirm graph capture is on and sampling runs on the GPU in the
   exact build: Nib's exact GPU sampler decoded 113-157 tok/s against ~31 at `top_k 0`
   ([`20261125-nib-bdc9307`](../../results/20261125-nib-bdc9307/README.md)), and graph capture is
   also where that build crashed (`hipGraphInstantiate`).
3. **Speculative drafter.** Check the draft LM head first: Nib `1b74907` prunes DSpark's head to
   32,768 static plus dynamic rows (`dspark_mtp.cpp:391-460`); a full-vocab head costs about a GB
   per step (the 27B's 0.715 GB in [`ceilings.md`](../measurements/ceilings.md)). Then sweep `k` per
   depth (n=4 lost 8% at 240K, [`speculative.md`](../measurements/speculative.md)) and verify
   decode-style, not only greedy. Decompose `tok/s = accepted tokens per step / step time`:
   acceptance alone is not speed (p-min 0.8: 67% to 96% acceptance, no gain).
4. **Weight and KV quant.** Measure KV against `f16` with KLD before adopting a mix
   ([`kv-quality.md`](../measurements/kv-quality.md)) and label each trade lossy or lossless: KV
   `q8_0/q8_0` is 0.000587 KLD, `q8_0/q5_1` 0.000744. Cut weights only with the same parity check.
5. **Prefill batching and host memory.** `-ub 256` for the 27B at 262K, `--ubatch 1024` for Nib,
   `--chunk 2048` for `maya-ik2`; `--ctx-checkpoints 10` and `--cache-ram 12288`
   ([`memory.md`](../measurements/memory.md)). Verify every default you rely on in the exact
   binary's `--help`: defaults drift between versions and backends
   ([`new-model.md`](new-model.md)).

## 3. Noise and measurement discipline

- Serialize GPU jobs with [`bench/gpu_queue.sh`](../../bench/gpu_queue.sh) (`flock`); it refuses to
  start while a server is up.
- A delta under 10% needs A-B-A: `bench/gpu_queue.sh --runner ./arm.sh ctl cand ctl`; the candidate
  must beat both controls.
- One fixed `--timing-mode` for the whole comparison, and compare only rows with the same
  `timing_source` ([`bench/README.md`](../../bench/README.md)):

```bash
bench/gpu_queue.sh --runner ./arm.sh ctl cand ctl   # one arm script starts the engine for $1
python3 bench/depth_http.py 8080 --depths 8192 258790 --timing-mode auto --out cand-depth.json
```

- Check `loops` in every row; a looping rep is not a throughput sample, rerun or discard it.
- Keep the 272 W cap and the hotspot in the same record ([`power-cap.md`](power-cap.md)) and wrap
  long runs in `systemd-inhibit` ([`bench/README.md`](../../bench/README.md)).
- Stop a server with `SIGINT` and let it drain (up to 60 s for `maya-ik2`); never `SIGKILL` it
  mid-prefill.
- Plateau rule: after three consecutive levers inside noise, stop, record them in
  [`TRIED.md`](../TRIED.md), and call the setup tuned.
- Fail-fast rule for challengers and sub-sweeps: never let a losing engine or configuration run to
  completion once early checkpoints (e.g. first headline depth or first arm) clearly lose to the
  current default or a better measured arm (e.g., >10% slower on decode or prefill with no knob
  able to close the margin, or failing a hard VRAM/quality gate). Stop it cleanly with `SIGINT`
  immediately, skip remaining sub-tests and sweep arms, record the measured evidence and early-stop
  reason in `results/` and [`TRIED.md`](../TRIED.md), and move on.

## 4. Six gates before adoption

| # | Gate | Check |
|---|---|---|
| 1 | Loads | `python3 scripts/launch.py <alias> --dry-run`, then a real start: fits VRAM plus margin, 0 evicted |
| 2 | Chat | `python3 scripts/smoke.py <alias>` |
| 3 | Reasoning separation | thinking in `reasoning_content`, non-empty `content`, `finish_reason` not always `length` |
| 4 | Tools round-trip | one tool call and its result through the harness |
| 5 | Long-context needle | `python3 bench/needle_http.py <port> <gsm8k-test.jsonl> --depths <depth>` |
| 6 | Speed and coding suite | `bench/depth_http.py <port> --depths <depth>` or `bench/spec_depth_bench.py --run --depth <depth>`; `bench/coding_suite.py --run` and `--compare` where quality can change |

A setup that fails one gate is not adopted or published, however fast it is. Results go where
[`STYLE.md`](../STYLE.md) §8 says.

## Re-run the hardware baseline after a major version

A ROCm, rocBLAS or kernel-driver major version: re-run
`results/20261202-hw-ceilings-272w/raw/run.sh results/<YYYYMMDD>-hw-ceilings-272w/raw/measurements.json`
under `systemd-inhibit` (a new dated result; never overwrite the 2026-12-02 record) and update
[`ceilings.md`](../measurements/ceilings.md) before comparing anything, since a stale ceiling has
already supported a wrong recommendation.
