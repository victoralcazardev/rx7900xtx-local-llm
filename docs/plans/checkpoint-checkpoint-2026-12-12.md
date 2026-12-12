# Checkpoint: `amd-engine` Vulkan SC117 backend & 360k verification

## Branch & state

- **Branch:** `checkpoint/2026-12-12` (branched from `main`)
- **WIP commit:** `321f476` (`wip(amd-engine): checkpoint Vulkan SC117 backend and 360k verification`)
- **Done:**
  - Built and installed merged [Maggus407/AMD-XTX-Qwen4-Engine](https://github.com/Maggus407/AMD-XTX-Qwen4-Engine) `6982072` + [jarojarojaro-jaro/7900-xtx](https://github.com/jarojarojaro-jaro/7900-xtx) `5329fb2` (17 SC117 patches) + untiered `pf_stage` guard (`&& cache.tiered()`, `score_stride(cache.ctx)` in `crates/engine/src/decode/prefill/attn.rs`) in local engines dir (`amd-engine-6982072-sc117-vulkan-gfx1100`, wired in git-ignored `local.linux.toml`).
  - Calibrated Spanish+English+Code 40,960-token draft shortlist (`draft_vocab_es_q4x.u32`): held-out Spanish coverage 65.17% → 99.14%, fresh Spanish decode 150.9 → 257.5 tok/s (+70.6%, shortlist misses 49 → 2).
  - Verified on RX 7900 XTX (272 W, 31.25 GiB RAM, Mesa `26.3.2`): `cargo test --workspace --release` 0 failed; `verify_sc117_kernels` 0 failures; `sc117_oracle_parity` KL `3.251e-10` (16/16); greedy `fib(n)` exact match vs. Avalon; 160K cache restore 99.99% in 0.46 s (`PREFIX_CACHE_MB=6144`); RAM-protected vision (`--vision-reserve 2560`) 0.20 s/image; 33K/259K/337K decode 179–273 tok/s (`2,585 MiB` free at `360k`); 20/20 needles to 335K; coding suite 6/6 (`--rescore` 6/6) in 191.3 s vs. Avalon 314.2 s (1.64× faster).
  - Integrated `amd-engine` backend in `scripts/manifest.py`, `scripts/launch.py`, `bench/gpu_queue.sh`, `models.toml` (`qwen4-sc117-amd` profiles `262k` & `360k`, Avalon still default), `local.example.toml`, tests (365/365 OK), `docs/sop/upstream-watch.md`, `docs/ENGINES.md`, `docs/STATUS.md`, and `results/20261212-qwen4-amd-engine-vulkan/README.md`.
- **Half done:**
  - 80-query Spanish RULER (`_tmp/amd-engine-phase2/run_ruler.sh` writing `_tmp/amd-engine-phase2/spanish-ruler-80.json`): 32K (20/20, 353.4 tok/s) and 128K (20/20, 343.1 tok/s) completed; 240K and 330K were still running at handoff.
  - Exact next edit: read `_tmp/amd-engine-phase2/spanish-ruler-80.json` and append the 240K/330K rows to `results/20261212-qwen4-amd-engine-vulkan/README.md` (lines 72–76).

## Next task

1. Read `_tmp/amd-engine-phase2/spanish-ruler-80.json` (if finished; otherwise check `pgrep -a amd-engine-serv` or re-run only 240K/330K) and update `results/20261212-qwen4-amd-engine-vulkan/README.md`.
2. Decide with the user whether to promote `qwen4-sc117-amd` (`262k` or `360k`) to default in `models.toml` + `docs/DECISIONS.md` + `docs/STATUS.md` + `README.md` + `CHANGELOG.md` and cut the official GitHub release (`docs/sop/publish-sync.md`).
3. Optional follow-up requested by the user: wire an isolated clean native `pi` harness profile (no Claude Code, no overlap with Gentle Shell) using `local-360k` with ~40% (~141K) auto-compaction, and optionally compare Unsloth's 11.52 GB `IQ4_NL` n-gram table vs. `Q8_0` on 31.25 GiB RAM.
- **Verification commands:**
  - `python3 scripts/check-sync.py && python3 scripts/check-repo.py && python3 -m unittest discover -s tests`
  - `python3 scripts/launch.py qwen4-sc117-amd --profile 360k --dry-run`

## Repo & memory cues

- Follow `AGENTS.md` (English for all tracked files, Spanish replies, word budgets: `README` ≤ 1,000, `AGENTS` ≤ 900, `STATUS` ≤ 1,000, `TRIED` ≤ 1,200, no personal paths in tracked files).
- If this note disagrees with `git status` or `git log`, the repo wins — update this note.
- Local merged source checkout (git-ignored): `_tmp/amd-xtx-qwen4-engine` branch `sc117-head` (`be7dd6f`).

## To document

- `docs/DECISIONS.md` & `docs/models/qwen4.md`: record the adoption/opt-in decision for `amd-engine`, `AMD_ENGINE_PLE_POPULATE=0` on 31.25 GiB RAM (vs. `pop1` 2.9 GiB zram / Stremio order-0 alloc warning), `draft_vocab_es_q4x.u32` (+70.6% fresh Spanish), and `--vision-reserve 2560`.
- `docs/SOURCES-upstream.md`: add primary-source rows for `Maggus407/AMD-XTX-Qwen4-Engine` (`6982072`) and `jarojarojaro-jaro/7900-xtx` (`5329fb2`).
- `engine-patches/`: optionally export a small patch documenting the untiered `pf_stage` merge fix (`&& cache.tiered()` + `score_stride(cache.ctx)`) and `draft_vocab_es_q4x.u32` build recipe if `amd-engine` is promoted to default.
- Linux `pgrep -x` 15-char `comm` truncation gotcha: `amd-engine-server` appears as `amd-engine-serv` (already handled in `manifest.py`, `launch.py`, `gpu_queue.sh`).
- Non-fatal `amdgpu: Fence fallback timer expired on ring comp_1.3.0` observed once during 337K cold prefill at `PF_MAX_TOK=2048` (0 resets/hangs; worth checking `PF_MAX_TOK=1024` if it recurs).

## Resume prompt

- With `/goal`:
  `/goal Resume from docs/plans/checkpoint-checkpoint-2026-12-12.md on checkpoint/2026-12-12: check git status/log, do the next task, print a 2-line es update per wave. Do not push; stop on 2 failures.`
- Plain:
  `Resume from docs/plans/checkpoint-checkpoint-2026-12-12.md on checkpoint/2026-12-12: check git status/log, do the next task, print a 2-line es update per wave. Do not push; stop on 2 failures.`
