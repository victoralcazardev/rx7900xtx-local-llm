# Checkpoint — `feat/qwen4-ultimate`

- **Date:** 2026-12-08
- **Branch:** `feat/qwen4-ultimate` (HEAD `052e67e` before this note)
- **Active plan:** `odd/plans/20261207-qwen4-ultimate-setup-plan.md` (git-ignored local plan; authoritative checkboxes + Progress Ledger)
- **Repo rules cue:** Follow `AGENTS.md` and `docs/STYLE.md` §8 (English tracked files, zero personal paths, `check-repo.py` + `unittest`, stay logged out of `gh` until Wave 7 human gate). If this note disagrees with `git status`/`git log`, the repo wins — update the note. Remember to delete this temporary checkpoint note before the Wave 6C pre-release commit.

## Completed (Waves 1–3 + Wave 4 T11)

- **Wave 1 (`a8cf989`):** NVMe temp/cache dirs, 6-binary `bench/gpu_queue.sh` guard + unit test (372 tests PASS), `SC117` MTP 2026-12-07 safe-copy (`sha256 8c10000e...`, Dec 6 untouched), `mtp-Qwen4-35B-A3B-20261207-Q8_0.gguf` (`09ee7bbe...`), `mmproj-Qwen4-35B-A3B-BF16.gguf` (`93d26db1...`).
- **Wave 2A–2B:** Side-by-side rootless ROCm 10.2.0 (`therock-dist`, HIP `7.17.26434`, `/opt/rocm` 10.1 untouched), `Strata 0.1.76` (`hip-rx7900`), `Avalon 2526ed9b4` (ROCm 10.2, HIP-only, `FLASH_ATTN_EXT` 22/22 PASS, pure ROCm 10.2 runtime), `fb78456b1` ROCm 10.1 rollback smoke OK, `project-maya v1.2.6` (`maya-qwen4moe` HIP `gfx1100`).
- **Wave 3 (`4619992`):**
  - T7: ROCm 10.2.0 272 W hardware ceilings (`results/20261207-hw-ceilings-272w-rocm102/`, `docs/measurements/ceilings.md`).
  - T8: Avalon `2526ed9b4` A-B-A vs `fb78456b1` (+9.7%/+6.1% pp, +9.9%/+2.7% tg, -848 MiB peak VRAM); embedded MTP 2026-12-07 `emb-n2` won (148.0 tok/s 4-cell mean, 8/8 greedy identical, 0 loops); `-md Q8_0` lost (-18.0% even with `-ngld all`).
  - T9: `-b 4096 -ub 4096` won (3,779 MiB free vs 2,036 MiB `<2048` gate for `8192`); 16/16 needles; 0/8 refusals; GSM8K 192q A/B parity (`186/192` vs `187/192`, Q48–191 `140/144` vs `139/144`); 50/50 A→B→A cache soak cycles (`97.7–100%` restore, `0.87 s` median, 0 hangs).
  - T10: Wired into `models.toml`, `local.linux.toml`, `results/INDEX.md`; `smoke.py` OK (`140.8 tok/s`), `check-sync.py`, `check-repo.py`, 372 tests PASS.
- **Wave 4 T11 (`052e67e`):** `bench/coding_suite.py` **6/6 PASS** (`CS1/3/4/5/6` 1/1, `CS2` 2/3 — seed 1 missed only the `def iequals` stub in `more.pyi`, seeds 2 & 3 passed; 2–3x faster than 27B baseline; 8/8 `--rescore` OK; 0 loops; 0 CJK chars).

## Half Done & Next Task

- **Half done — Wave 4 T12 (`bench/longctx_quality.py`, `--variants q8q8-mtp1`):**
  - `--smoke` OK; 1-doc 32K preflight 4/4 (100% exact, `command.json` verified).
  - Full 32K/128K/240K run reached **40/60** (`32K: 20/20`, `128K: 20/20`) before clean `SIGINT` stop for checkpoint (partial output parked in `_tmp/checkpoint-partial/longctx-20261208-004002/`, GPU clean).
- **Exact next step (T12):**
  1. Re-run full 32K/128K/240K Spanish RULER (`--variants q8q8-mtp1`, `--ctx 262144`, `--mtp-n 2`, `--extra "-b 4096 -ub 4096 --cache-ram 6144"` — NEVER put `--spec-type`/`--spec-draft-n-max`/`--ctx-checkpoints` in `--extra`, pass `BENCH_MODEL` = Dec 7 SC117 GGUF, wrap in `systemd-inhibit` + `bench/gpu_queue.sh`, `IA_BENCH_INHIBITED=1`, `BENCH_EXPECT_POWER_CAP_W=272`, `TMPDIR` on NVMe).
  2. Check `scores.json` (≥95% exact retrieval, exit 0), record CJK leak count (do NOT auto-apply LoRA), sanitize personal paths, write `results/20261207-qwen4-quality/README.md`, update `results/INDEX.md` and `docs/models/qwen4.md`, commit Wave 4, mark T12 `[x]`, emit 2-line Spanish Wave 4 update.
- **Remaining waves after Wave 4:**
  - **Wave 5 (T13–T15):** Report-only 262K shootout (`maya-qwen4moe v1.2.6` + `Strata 0.1.76` using `./strata` NOT `strata-q4-lite`; NO edits to `models.toml`/`launch.py`/`manifest.py`/`bench/`).
  - **Wave 6A (T16–T17):** 0-VRAM CPU Vision (`mmproj` + `--no-mmproj-offload`) + non-blocking guarded `524k` trial.
  - **Wave 6B (T18–T20):** Parallel doc & watchlist sync (`STATUS.md`, `DECISIONS.md`, `README.md`, `ENGINES.md`, `TRIED.md`, `CHANGELOG.md`, `upstream-watch.md`, `SOURCES-upstream.md`, `models/qwen4.md`).
  - **Wave 6C (T21):** Delete this checkpoint note, verify word budgets + checks, stage MIT Avalon tarball in `_tmp/release/` (patch `libggml-hip.so` `RUNPATH` to `$ORIGIN` so `readelf -d` and `strings` have zero personal paths!), commit, and **STOP BEFORE WAVE 7 HUMAN GATE**.

## To document

Persist these discoveries during Wave 4 / Wave 6B doc updates (or via `document-knowledge` if available):

1. **ROCm 10.2 runtime `RUNPATH` rule:** `rocm-10.2/lib/libamdhip64.so.7` resolves `librocm_kpack.so.0` via `$ORIGIN`; symlinking `libamdhip64.so.7` into the Avalon engine dir breaks GPU init (falls back to CPU). Without that symlink, `libggml-hip.so` loads pure ROCm 10.2 cleanly (`22/22 FLASH_ATTN_EXT PASS`). For Wave 6C release tarball, patch staged `RUNPATH` to `$ORIGIN`.
2. **External `-md Q8_0` MTP on Avalon:** Default `-ngld auto` offloads external MTP draft to CPU; even with `-ngld all` on GPU, `-md Q8_0` is **-18.0% slower** than embedded MTP 2026-12-07 `n=2` (`121.4` vs `148.0 tok/s`) with +359K `majflt`.
3. **Avalon `b48f0d84` (`BF16 hyper-connections`):** Causes small greedy trajectory differences vs `fb78456b1` (46/48 vs 48/48 on first 48 GSM8K), confirmed statistical parity on 192 questions (`186/192` vs `187/192`; Q48–191 `140/144` vs `139/144`).
4. **Strata `0.1.76` CLI quirk:** `./strata --help` segfaults (`exit 139`) after printing usage; bare `./strata` prints full usage cleanly (`exit 2`).
5. **Host resource coordination:** Other agents share this 31.25 GiB host (transient `ffmpeg` clips and Brave/Plasma VRAM swings 0.7–1.6 GiB); keep `TMPDIR`/`HF_HOME` on NVMe, serialize GPU via `bench/gpu_queue.sh`, and print super-short Spanish mini-reports after every test plus 2-line wave updates.

## Resume prompt

- With `/goal`:
```text
/goal Resume from docs/plans/checkpoint-feat-qwen4-ultimate.md on feat/qwen4-ultimate: verify git status/log, continue next unfinished task, print 2-line Spanish wave updates. Do not push; stop on 2 failures.
```

- Plain / without `/goal`:
```text
Resume from docs/plans/checkpoint-feat-qwen4-ultimate.md on feat/qwen4-ultimate: verify git status/log, continue next unfinished task, print 2-line Spanish wave updates. Do not push; stop on 2 failures.
```
