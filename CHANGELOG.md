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
