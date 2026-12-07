# Changelog

All notable changes to this project are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Older entries (2026-09 through 2026-11) are
frozen in [`docs/archive/changelog-2026.md`](docs/archive/changelog-2026.md).

## [Unreleased]

### Changed

- **Qwen4-35B-A3B default (`qwen4-sc117-avalon` / `262k`) stage 4 tuned** (2026-12-06): added `--cache-ram 6144` (fixes Avalon auto-disable; 99.7% 180K prompt restore in 0.32 s vs. 84.4 s cold, 4.20 GiB `RssAnon`, 0 VRAM), `-b 4096 -ub 4096` (prefill **4,207 / 3,786 tok/s**, +73% / +80% over default `-ub 512`; decode **125.3 / 110.9** prose, **134–138 / 119** novel code at 33K / 260K; 16/16 needles; 3.0 GiB free), and `vram_gib = 20.6`; locally verified MTP `n=2` over `n=3/4` (-10..-24%); `--no-warmup`/`-lm mmap` and n-gram stacking (+96% verbatim 260K copy, -5.4..-5.7% raw median 260K novel code) not adopted ([`results/20261206-qwen4-flags-clean/`](results/20261206-qwen4-flags-clean/README.md), [`docs/STATUS.md`](docs/STATUS.md)).
- **Default setup is now `qwen4-sc117-avalon` / `262k`** (2026-12-06): Qwen4-35B-A3B abliterated GSQ-RCO `IQ3_XXS` (SC117, sha256 `2904df73…`, 15.54 GB) on **Avalon `fb78456b1`** with the new `avalon` backend, 262,144 context, KV `q8_0`/`q8_0`, embedded MTP n=2, card sampling: 118.7 / 112.2 tok/s decode and 2,318 / 2,173 tok/s prefill at 33K / 259K, GSM8K 48/48, needles 16/16, 0/8 refusals, ~4.4 GiB VRAM free at 262K ([`results/20261206-qwen4-quant-gate/`](results/20261206-qwen4-quant-gate/README.md), [`docs/STATUS.md`](docs/STATUS.md)).
- `inkling2-mini-huihui-nib` / `262k-nib` (Huihui Inkling-2-Mini IQ3_S, 16.6 GiB with vision, ~6.9 GiB free, 98–114 tok/s, GSM8K 47/48, needles 16/16) stays configured as the rollback setup on **Nib `1b74907` + PR #20 + thinking-cap patch** (+6.2–8.5% prefill); `inkling2-mini-unbound-nib` stays as the optional max-speed NVFP4 alias; Tintero PR #60 and `--sparse-meta q4` measured and not adopted ([`results/20261201-huihui-gsqrco-tintero-nib/`](results/20261201-huihui-gsqrco-tintero-nib/README.md)).
- Docs follow the new default: `README.md` rewritten around it (what the repository is, the current default with its numbers, one launch command, where things live), and the Qwen4 27B/Flash config template dropped — it described a file that does not exist ([`docs/models/qwen4.md`](docs/models/qwen4.md), [`docs/STATUS.md`](docs/STATUS.md)).
- Repo cleanup: archived 2026-09..11 changelog and finished experiments/surveys, brought `README.md`/`STATUS.md`/`TRIED.md` back within word budgets, retired obsolete one-off bench scripts, deduplicated engine patches and launcher helpers, and exempted RFC 2606 `.example` domains in `scripts/check-repo.py`.

### Added

- `avalon` launcher backend (freriadoc/Avalon, `qwen4-sc117-avalon`), its HIP KV pairs in `scripts/manifest.py` (`q8_0`/`q8_0` and `q8_0`/`q4_0` among them), and the Qwen4-35B-A3B evidence folders: engine screen, quant gate, KV and the stopped `-ub` sweep ([`results/INDEX.md`](results/INDEX.md)).
- Promoted engine-agnostic OpenAI HTTP benchmark runners (`bench/depth_http.py`, `bench/gsm8k_http.py`, `bench/needle_http.py`) with unit tests (`tests/test_http_benches.py`) so future `nib`/`maya`/`llama.cpp`/`Strata` rounds do not copy scripts into `results/*/raw/` ([`bench/README.md`](bench/README.md)).
- `bench/depth_http.py --timing-mode {auto,timings,sse}` fixes one timing source per run and flags looping generations (`loop`, `loops`, `timing_source`); `bench/gpu_queue.sh` serializes GPU jobs with `flock` and runs `ctl -> cand -> ctl` arms back to back ([`bench/README.md`](bench/README.md)).
- `scripts/gguf_bytes.py` (exact tensor bytes per GGUF group, stdlib only) and `scripts/ceiling.py` (versioned profile JSON) give `[conservative, optimistic]` decode and prefill ceilings, built on a measured RX 7900 XTX 272 W baseline — 902.3 GB/s read-only, 117.2 TFLOPS FP16, 2.54 µs dispatch ([`docs/measurements/ceilings.md`](docs/measurements/ceilings.md), [`results/20261202-hw-ceilings-272w/README.md`](results/20261202-hw-ceilings-272w/README.md)).
- Reusable hill-climb procedure for any engine, model, quant, drafter or flag: ceilings first, lever order, A-B-A controls through the GPU queue, plateau stop rule and six adoption gates ([`docs/sop/optimize-setup.md`](docs/sop/optimize-setup.md)).
