# bench/

Benchmark scripts behind `docs/measurements/`. They talk directly to a running (or self-started)
server with their own GPU telemetry, thermal abort (`Monitor`), and VRAM/GTT tracking.

Always wrap GPU runs in `systemd-inhibit --what=sleep:idle --mode=block` (suspending with full
VRAM hangs on resume):

- `depth_bench.py`: requires `IA_BENCH_INHIBITED=1` and `--inhibitor-ok` for `--smoke` and `--run`.
- `longctx_quality.py`, `concurrency_bench.py`: `--smoke` is offline; `--run` requires
  `IA_BENCH_INHIBITED=1` and `--inhibitor-ok`.
- `spec_depth_bench.py` (`--run`), `coding_suite.py` (`--run`, `--freeze-pack`): require
  `IA_BENCH_INHIBITED=1`. (`coding_suite.py --smoke/--verify-fixtures/--rescore/--compare` and
  `summarize.py` are offline.)
- `strata_longctx_quality.py`, `compaction_replay.py`: attach to an already-running server on `:8080`.

## Configuration

| Variable | Meaning |
|---|---|
| `BENCH_SERVER` | path to the `llama-server` binary under test |
| `BENCH_MODEL` | path to the GGUF under test |
| `BENCH_WIKI` | path to a `wikitext-2-raw` `wiki.train.raw` corpus |
| `BENCH_OUT` | output directory (default: `bench/res`; ignored by `longctx_quality.py`, `strata_longctx_quality.py`, `coding_suite.py`) |
| `BENCH_DFLASH_MODEL`, `BENCH_MODEL_NO_MTP` | DFlash draft GGUF & base model (`spec_depth_bench.py` `dfl3`/`dfl5`/`dfl7`) |
| `BENCH_MAX_HOTSPOT_C` | `Monitor` hotspot abort threshold, default `104` °C ([thermals-power.md](../docs/measurements/thermals-power.md)) |
| `BENCH_EXPECT_POWER_CAP_W` | expected GPU power cap (W); warns on stderr for ≥128K runs if sysfs `power1_cap` is higher |

## Thermal and power guards

All server-driving scripts (`depth_bench.py`, `spec_depth_bench.py`, `concurrency_bench.py`,
`longctx_quality.py`, `coding_suite.py`) share `depth_bench.py`'s `Monitor` (aborts after 3
consecutive readings with edge ≥ 95°C, hotspot ≥ `BENCH_MAX_HOTSPOT_C`, or evicted VRAM > 512 MiB)
and read-only sysfs `check_power_cap()`.

## Scripts

| Script | Measures |
|---|---|
| `coding_suite.py` | Fixed 6-task coding agent suite (`bench/coding_suite_tasks/`, git worktrees, `--smoke`, `--verify-fixtures`, `--rescore`, `--compare`). Design: [`ENGINES-EXPERIMENTS.md`](../docs/ENGINES-EXPERIMENTS.md#coding-suite-design-b1a-2026-10-18). |
| `depth_http.py` | Engine-agnostic decode/prefill depth sweep over `/v1/chat/completions` (works with `nib`, `maya`, `llama-server`, `Strata`); see [below](#depth_httppy-timing-modes-and-loop-detection). |
| `gpu_queue.sh` | `flock`-serialized GPU job queue; see [below](#gpu_queuesh). |
| `gsm8k_http.py` | Engine-agnostic greedy GSM8K accuracy runner over `/v1/chat/completions` (or `--raw` `/v1/completions`). |
| `needle_http.py` | Engine-agnostic seeded multi-needle long-context retrieval over `/v1/chat/completions`. |
| `spec_depth_bench.py` | Primary fixed-depth speed & speculative A/B sweep (`--depth`, `--variants`, `--kv`, `--extra`, `--temperature`). |
| `longctx_quality.py` | Spanish RULER multi-needle retrieval across depths (32K/128K/240K) and KV/MTP variants (`--output`, `--ctx`, `--mtp-n`, `--extra`). Exits nonzero on incomplete streams. |
| `strata_longctx_quality.py` | Adapter running `longctx_quality.py` retrieval against an already-running Strata server. |
| `compaction_replay.py` | Deterministic compacting coding-agent replay for `--ctx-checkpoints` and `scripts/cache_misses.py`. |
| `depth_bench.py` | Cold/warm KV depth matrix + shared `Monitor`/HTTP/sysfs helpers imported by the other scripts. |
| `concurrency_bench.py` | Multi-slot (`-np N`) concurrent streaming throughput and VRAM/GTT benchmark. |
| `summarize.py` | Formats a `depth_bench.py` `kv-*` output folder into a Markdown table. |
| `probe_ab.py` | Historical wrapper for `sudoingX/qwen38-mtp`'s `probe.py` (kept for [`results/20260927-probe-ab-262k/`](../results/20260927-probe-ab-262k/)). |

## `depth_http.py` timing modes and loop detection

`--timing-mode` fixes one rate source for the whole run; never compare arms measured with
different sources. Every output row carries `timing_source`.

`--instruction` replaces the request appended after the filler (default: continue the documentation
in prose). A coding request measures MTP acceptance on code instead of prose.

| Mode | Rates from |
|---|---|
| `timings` (default) | the server's `timings` (`prompt_per_second`, `predicted_per_second`; llama.cpp family) |
| `sse` | a streamed request: `pp = prompt_tokens / TTFT`, `tg = (completion_tokens - 1) / (t_end - t_first)`, token counts from the final `usage` chunk (`pp`/`tg` stay `null` without it; SSE chunks are never counted as tokens) |
| `auto` | one unmeasured probe (`max_tokens=4`): `timings` when both rates come back, else `sse` |

Each rep's full text (`content` + `reasoning_content` + `reasoning`) is checked for a
repetition loop (more than half of the word 8-grams repeated, over 50 8-grams). The row's `loops`
counts looping reps and a warning goes to stderr: their rates are not representative.

## `gpu_queue.sh`

Runs one GPU job at a time under an exclusive `flock` on `$GPU_QUEUE_LOCK` (default
`${XDG_RUNTIME_DIR:-/tmp}/rx7900xtx-gpu-$UID.lock`); a second job waits. It refuses to start
while `pgrep -x "llama-server|maya-ik2|nib"` finds a server (`--allow-running` skips that), logs
start/end timestamps, and exits with the job's exit code.

```bash
bench/gpu_queue.sh -- python3 bench/coding_suite.py --smoke
bench/gpu_queue.sh --runner ./my_arm.sh ctl cand ctl   # A-B-A; stops at the first failing arm
```

Stop a job with `SIGINT` and let it drain (up to 60 s for `maya-ik2`); never `SIGKILL` a server
mid-prefill.

## `--extra` and examples

`depth_bench.py`, `spec_depth_bench.py`, `concurrency_bench.py`, and `longctx_quality.py` accept
`--extra "<flags>"` (shlex-split, appended to `llama-server`, recorded in `command.json`).
On Avalon, `longctx_quality.py` must be invoked with `--variants q8q8-mtp1 --mtp-n <N>` (its default
variants include `q8q51` and `mtp0`, which hangs Avalon at warmup), and `--extra` rejects flags that
collide with the script's hardcoded args (`--spec-type`, `--spec-draft-n-max`, `--ctx-checkpoints`).

```bash
# Speculative / engine A/B at 240K
systemd-inhibit --what=sleep:idle --mode=block env IA_BENCH_INHIBITED=1 \
  python3 bench/spec_depth_bench.py --run --depth 240000 --variants n3-map --tag my-arm

# Coding suite
python3 bench/coding_suite.py --verify-fixtures
python3 bench/coding_suite.py --smoke
systemd-inhibit --what=sleep:idle --mode=block env IA_BENCH_INHIBITED=1 BENCH_EXPECT_POWER_CAP_W=272 \
  python3 bench/coding_suite.py --run --label my-run
python3 bench/coding_suite.py --compare <base-run> <candidate-run>
```

## Retired scripts

Historical one-off scripts removed from `bench/` (still preserved in git history):
`ladder_bench.py` (early OOM shortlist), `oom_probe.py` (superseded by `--fit on`), and
`spec_bench.py` (superseded by `spec_depth_bench.py`).
