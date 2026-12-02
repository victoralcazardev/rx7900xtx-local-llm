# Changelog

All notable changes to this project are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Older entries (2026-09 through 2026-11) are
frozen in [`docs/archive/changelog-2026.md`](docs/archive/changelog-2026.md).

## [Unreleased]

### Changed

- Default setup is now `inkling2-mini-huihui-nib` / `262k-nib` (`Huihui-Inkling-2-Mini-abliterated-GSQ-RCO-IQ3_S.gguf`, 16.6 GiB VRAM with vision ON, ~6.9 GiB free, 98–114 tok/s, GSM8K 47/48, needles 16/16) on **Nib `1b74907` + PR #20 + thinking-cap patch** (+6.2–8.5% prefill); `inkling2-mini-unbound-nib` stays as the optional max-speed NVFP4 alias; Tintero PR #60 and `--sparse-meta q4` measured and not adopted ([`results/20261201-huihui-gsqrco-tintero-nib/`](results/20261201-huihui-gsqrco-tintero-nib/README.md)).
- Repo cleanup: archived 2026-09..11 changelog and finished experiments/surveys, brought `README.md`/`STATUS.md`/`TRIED.md` back within word budgets, retired obsolete one-off bench scripts, deduplicated engine patches and launcher helpers, and exempted RFC 2606 `.example` domains in `scripts/check-repo.py`.

### Added

- Promoted engine-agnostic OpenAI HTTP benchmark runners (`bench/depth_http.py`, `bench/gsm8k_http.py`, `bench/needle_http.py`) with unit tests (`tests/test_http_benches.py`) so future `nib`/`maya`/`llama.cpp`/`Strata` rounds do not copy scripts into `results/*/raw/` ([`bench/README.md`](bench/README.md)).
- `bench/depth_http.py --timing-mode {auto,timings,sse}` fixes one timing source per run and flags looping generations (`loop`, `loops`, `timing_source`); `bench/gpu_queue.sh` serializes GPU jobs with `flock` and runs `ctl -> cand -> ctl` arms back to back ([`bench/README.md`](bench/README.md)).
- `scripts/gguf_bytes.py` (exact tensor bytes per GGUF group, stdlib only) and `scripts/ceiling.py` (versioned profile JSON) give `[conservative, optimistic]` decode and prefill ceilings, built on a measured RX 7900 XTX 272 W baseline — 902.3 GB/s read-only, 117.2 TFLOPS FP16, 2.54 µs dispatch ([`docs/measurements/ceilings.md`](docs/measurements/ceilings.md), [`results/20261202-hw-ceilings-272w/README.md`](results/20261202-hw-ceilings-272w/README.md)).
- Reusable hill-climb procedure for any engine, model, quant, drafter or flag: ceilings first, lever order, A-B-A controls through the GPU queue, plateau stop rule and six adoption gates ([`docs/sop/optimize-setup.md`](docs/sop/optimize-setup.md)).
