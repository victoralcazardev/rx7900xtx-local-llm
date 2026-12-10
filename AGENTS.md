# rx7900xtx-local-llm

Config, launcher, benchmarks and write-ups for long-context LLMs on an **AMD Radeon RX 7900 XTX
(24 GB, RDNA3, gfx1100)** across ROCm/HIP engines (Avalon, Nib, Maya, `llama-server`; Vulkan as
reference).

## Start here

| Read | When |
|---|---|
| `docs/STATUS.md` | Every task: default setup, headline numbers, flag rationale, open questions |
| `docs/STYLE.md` §8 | Before writing or moving any doc, result or finding (owners, word budgets) |
| `docs/TRIED.md` | Before proposing a flag, engine, quant or setting: it may already have lost |
| `docs/DECISIONS.md` | Before changing the default setup, `models.toml` or a documented policy |
| `docs/sop/upstream-watch.md` | Starting an optimization session: upstream delta across watched engines, models and runtimes |
| `docs/sop/optimize-setup.md` | Making an engine, model, quant, drafter or flag faster: levers and six adoption gates |
| `docs/sop/publish-sync.md` | **Cutting an official GitHub release** (new default model/engine) or syncing GitHub surfaces after pushing |
| `docs/sop/` | Launching, adding a model (`new-model.md`), building/releasing an engine (`update-engine.md`), power cap |
| `docs/measurements/<topic>.md` | Detailed evidence behind a number in `STATUS.md` |

## Repository rules

- Chat replies follow the user's language; every tracked file is English (code, comments, docs,
  CLI help, program output, commit messages).
- Publish only what another RX 7900 XTX owner can reuse or verify: config, launcher, benchmark
  scripts, patches and write-ups with pinned versions and reproducible commands. Machine paths,
  weights, binaries, archives and scratch notes stay local (`local*.toml`, `odd/`, `_tmp/` are
  git-ignored).
- `models.toml` is the single source of truth for models, profiles, sampling and flags;
  `local.toml` (from `local.example.toml`) holds `models_root` and engine binaries.
- `CLAUDE.md` is a symlink: edit `AGENTS.md`.
- Python 3.11+, stdlib only, except `scripts/gguf_info.py` (`gguf`) and optional PyYAML in
  `scripts/check-sync.py`. Use `python3`.
- Engine builds are single-backend (one Vulkan or one ROCm/HIP binary); mixed builds route MTP to
  ROCm0 and disable it (llama.cpp #23199).

## Commands

- Launch: `python3 scripts/launch.py [alias] [--profile P] [--dry-run] [--background]` (logs to `_tmp/logs/`; read the newest log before analyzing a session).
- Cache audit: `python3 scripts/cache_misses.py _tmp/logs/<log>`.
- Checks: `python3 scripts/check-sync.py`, `python3 scripts/smoke.py <alias>`, `python3 scripts/gguf_info.py <path>`.
- Done means both pass: `python3 scripts/check-repo.py` and `python3 -m unittest discover -s tests` (stdlib, offline; CI runs the same).

## Model and flag rules

- **Start from the newest release** of every engine, model and quant (`docs/sop/upstream-watch.md`); older builds stay only as rollback or measured reference.
- **Read the vendor's Hugging Face model card first**, even when another quant of the family is configured. Card sampling, native context and thinking format win over GGUF `general.sampling.*` and copied profiles; note discrepancies in `models.toml`.
- Set only keys the vendor states; leave unmentioned keys (e.g. `top_p`) unset. Exception: `--min-p 0.0` (overrides llama.cpp's `0.05` default).
- Include a flag only if it changes the default of **the exact binary you run**; verify `--help` before copying flags across builds.
- Thinking: keep `--reasoning-format` at `auto`; add `--reasoning-budget` only after observing empty `content` with `finish_reason: length`.
- Match `-c` to the harness window (verify fit with `--fit on --fit-target <N>`). Quantized KV is the default policy; verify parity against `f16` per backend.
- Real inference validates a config, not model load. Measure `--mlock` before enabling it (host-freeze risk under RAM pressure).

## Official GitHub release (new default model or engine)

Cutting an official release is part of adopting a new default model or engine, not a follow-up chore. Full recipe and commands: [`docs/sop/publish-sync.md`](docs/sop/publish-sync.md) and [`docs/sop/update-engine.md#publish-a-release`](docs/sop/update-engine.md#publish-a-release).

1. **Gate & sync docs**: adoption gates recorded in `results/` and owner docs; `models.toml`, `docs/STATUS.md`, `docs/ENGINES.md`, `docs/DECISIONS.md`, `README.md`, `CHANGELOG.md` updated; word budgets met (`README` ≤ 1,000, `AGENTS` ≤ 900, `STATUS` ≤ 1,000, `TRIED` ≤ 1,200); `smoke.py`, `check-sync.py`, `check-repo.py` and `unittest` pass on clean `main`.
2. **Engine release (`Latest`)**: tag `<engine>-<ref>-rocm<ver>-gfx1100` with tarball (binaries, libs, `LICENSE`, `engine-patches/`, `BUILD.txt` with commit, toolchain, flags, check counts and lib SHA-256). Exclude ROCm runtime, weights and personal paths (`readelf -d`, `strings | grep "$HOME"`, `tar -tzf`); mark `--latest` and un-mark older engine releases (`--latest=false`).
3. **Repo snapshot release**: tag clean `main` as `vYYYY.MM.DD` (`--latest=false` so the default engine stays `Latest`), listing the new default model, engine, headline numbers and test counts.
4. **Sync GitHub surfaces**: update About description, topics, README tables/Credits and `docs/ENGINES.md` release links + SHA-256, then re-verify `check-repo.py` and `unittest`.

## Evidence discipline

- Treat subagent summaries as hypotheses; verify every citation in the primary source before recording it.
- Re-measure if an observation contradicts `docs/`.
- Flag any request that conflicts with a rule here and propose an alternative; when corrected, update the rule here or in `docs/STYLE.md` in the same change.
- On context compaction, keep: task path, commands + results, and every measured number with units and conditions.

## Coding-agent harness (optional)

Wire one `local-262k` provider (`contextWindow` 262144, or the target's `context_window` in `local.toml`) on `[defaults].port` (8080); `launch.py` picks the alias. Larger profiles use optional window-named entries (`local-315k`, `local-524k`), never model names. `check-sync.py` validates this only when `local.toml` defines `[harness]`. Wiring a new default covers every harness, Hermes Agent included (`docs/sop/new-model.md` step 6).
