# Qwen4-35B-A3B clean stage 4 (2026-12-06): `--cache-ram`, startup, `-ub`/`-b`, and coding speculative sweep

**What**: clean rerun of stage 4 on an idle host (superseding the VAAPI-contended
[2026-12-06 `-ub` sweep](../20261206-qwen4-flags/README.md)) plus the three high-leverage items from
the 2026-12-06 setup audit: host prompt cache (`--cache-ram`), startup time (`--no-warmup` /
`-lm mmap`), balanced `-ub`/`-b` sweep with needles, and coding-instruction speculative decoding
(MTP `n` and n-gram stacking).

**Conclusion: adopt `--cache-ram 6144`, `-b 4096 -ub 4096`, and `vram_gib = 20.6` in
`qwen4-sc117-avalon` / `262k`, and keep `--spec-type draft-mtp --spec-draft-n-max 2` (now locally
verified). Prefill rises +72.6% / +80.3% (`2,438 -> 4,207` and `2,100 -> 3,786 tok/s` at 33K / 260K)
with 16/16 needles, 0 loops, and 3.0 GiB VRAM free; `--cache-ram 6144` restores 99.7% of a 180K prompt
after a 20K side request in 0.32 s (vs. 84.4 s cold) at 4.20 GiB peak `RssAnon` and 0 VRAM delta.
`--no-warmup`/`-lm mmap`, MTP `n=3/4`, and n-gram stacking are not adopted.**

Owner doc: [`docs/models/qwen4.md`](../../docs/models/qwen4.md#stage-4-6-status-2026-12-06).

## Conditions

- RX 7900 XTX, 24,560 MiB, **272 W** permanent cap (`power1_cap = 272000000` verified before every arm).
- Host idle before every arm (`pgrep -a -x "llama-server|nib|maya-ik2|ffmpeg"` empty; desktop VRAM
  912–944 MiB across all runs; logged in `raw/conditions.txt`). All jobs serialized with
  `bench/gpu_queue.sh` under `systemd-inhibit --what=sleep:idle --mode=block`.
- Engine: Avalon `fb78456b1` (`~/engines/avalon-fb78456b1-linux-rocm-gfx1100`, Arch `libamdhip64.so.7`
  symlinked).
- Model: `SC117/Qwen4-35B-A3B-abliterated-GSQ-RCO-GGUF` `IQ3_XXS` shard 1 (sha256 `2904df73…`, 15.54 GB)
  + ISTA n-gram table `Q8_0` shard 2 (sha256 `537fac73…`, 21.76 GB, mmapped from NVMe).
- Base flags on all arms: `-c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics --temp 1.0 --top-k 20 --min-p 0.0`.

## 1. Host prompt cache (`--cache-ram 6144`)

Without `--cache-ram`, Avalon disables the prompt cache because shard 1 + mmapped shard 2 (34.7 GiB)
exceeds host RAM (31.3 GiB). `raw/sidecache_qwen4.py` runs `main(180K)` cold → `main(180K)` warm →
unrelated `side(20K)` → `main(180K)` after side:

```bash
BENCH_MODEL=<SC117> BENCH_WIKI=<wiki.train.raw> \
  python3 results/20261206-qwen4-flags-clean/raw/sidecache_qwen4.py \
  <avalon>/llama-server cram6144 6144 180000 results/20261206-qwen4-flags-clean/raw/cache-ram
```

| Step | Prompt tokens | `cache_n` | Re-prefilled | `prompt_s` | `wall_s` | `RssAnon` | `VmSwap` | Peak VRAM |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `main-cold` | 180,009 | 0 | 180,009 | 84.40 s | 84.82 s | 1,271 MiB | 0 | 20,117 MiB |
| `main-warm` | 180,008 | 179,494 | 514 | 0.30 s | 0.70 s | 1,311 MiB | 0 | 20,117 MiB |
| `side` (20K) | 20,007 | 0 | 20,007 | 8.38 s | 10.07 s | 4,302 MiB | 0 | 20,117 MiB |
| `main-after-side` | 180,010 | **179,494 (99.71%)** | 516 | **0.32 s** | **1.37 s** | 1,903 MiB | 0 | 20,117 MiB |

- Server log no longer prints `prompt cache disabled`. Peak `RssAnon` is 4,302 MiB (4.20 GiB, well
  under 16 GiB) with 0 MiB swap and 0 VRAM increase over baseline (desktop 939, idle 20,017, peak 20,117 MiB).
- **Adopted**: `--cache-ram 6144`.

## 2. Startup time (`--no-warmup` / `-lm mmap`)

`raw/startup_bench.py` timed load-to-`/health` (`ready_s`) and first two `/v1/chat/completions`
requests (greedy, `enable_thinking: false`) in A-B-C-A order with MTP `n=2` and `--cache-ram 6144`:

| Arm | Extra flags | `ready_s` | Req 1 wall (pp / tg ms) | Req 1 answer | Peak VRAM |
|---|---|---:|---:|---|---:|
| `default-1` | none | 56.36 s | 0.47 s (213 / 253) | `17 × 23 = 391…` | 20,067 MiB |
| `no-warmup` | `--no-warmup` | 56.15 s | 0.49 s (231 / 258) | `17 × 23 = 391…` | 20,055 MiB |
| `no-warmup-mmap` | `--no-warmup -lm mmap` | 57.36 s | 0.49 s (227 / 264) | `17 × 23 = 391…` | 20,055 MiB |
| `default-2` | none | 63.60 s | 0.55 s (241 / 305) | `17 × 23 = 391…` | 20,081 MiB |

- `-lm auto` already uses `mmap`, and load time is dominated by shard-1 weight transfer and buffer
  allocation, not warmup. Gate (≥30 s reduction) not met. **Not adopted**: keep default.

## 3. Clean balanced `-ub` / `-b` sweep + needles

`raw/run_ubatch_sweep.sh` (calling `results/20261206-qwen4-kv/raw/stage.sh`) discarded 1 warm-up arm
(`warmup`, 33K × 1 rep: pp 2,234.8, tg 115.21), then ran balanced order
`512 -> 1024 -> 2048 -> 4096 -> 4096 -> 2048 -> 1024 -> 512` (2 reps per depth per pass, 4 reps total
per arm; `loops: 0` on every rep; desktop VRAM 917–933 MiB):

| Arm (`-b` / `-ub`) | 33K pp (p1 / p2, mean) | 260K pp (p1 / p2, mean) | 33K tg (p1 / p2, mean) | 260K tg (p1 / p2, mean) | Peak / free VRAM |
|---|---:|---:|---:|---:|---:|
| `ub512` (2048 / 512, default) | 2,392.2 / 2,483.3 (**2,437.8**) | 2,044.1 / 2,155.1 (**2,099.6**) | 125.60 / 121.97 (123.79) | 109.38 / 102.10 (105.74) | 20,146 / 4,414 MiB |
| `ub1024` (2048 / 1024) | 3,123.6 / 3,151.1 (**3,137.4**, +28.7%) | 2,631.9 / 2,736.3 (**2,684.1**, +27.8%) | 118.20 / 113.73 (115.97) | 108.24 / 107.24 (107.74) | 20,454 / 4,106 MiB |
| `ub2048` (2048 / 2048) | 3,828.3 / 3,834.3 (**3,831.3**, +57.2%) | 3,402.0 / 3,400.3 (**3,401.2**, +62.0%) | 115.49 / 126.37 (120.93) | 113.38 / 108.44 (110.91) | 20,685 / 3,875 MiB |
| **`ub4096` (4096 / 4096)** | 4,202.6 / 4,210.6 (**4,206.6**, +72.6%) | 3,771.5 / 3,799.4 (**3,785.5**, +80.3%) | 124.13 / 126.38 (**125.26**) | 111.76 / 110.11 (**110.94**) | 21,472 / **3,088 MiB** |

- Pass-to-pass prefill spread on `ub4096` is 0.19% (33K) and 0.74% (260K). It beats `ub2048` by
  +9.8% / +11.3% prefill and leaves 3,088–3,102 MiB (3.02 GiB) VRAM free (≥2.5 GiB gate).
- Needles verification on `-b 4096 -ub 4096` (`raw/ubatch/ub4096-needles.*`): **16/16** exact
  (4/4 at 2K, 28K, 114K, 228K; peak VRAM 21,319 MiB, 3,241 MiB free).
- **Adopted**: `-b 4096 -ub 4096` and `vram_gib = 20.6` (measured process peak 20.1–20.6 GiB above
  desktop across sweeps).

## 4. Speculative decoding sweep on coding and copy/edit prompts

`raw/run_spec_arm.sh` ran `bench/depth_http.py` at 33K (`33,001–33,002` tok) and 260K (`260,238–260,239`
tok) with two explicit `--instruction` prompts (novel Python module + verbatim quote/edit from the
prompt) and a deterministic `temperature = 0, seed = 42` greedy parity check across all 8 arms
(`-b 4096 -ub 4096 --cache-ram 6144`; `loops: 0` on every rep).

### 4a. MTP draft length A-B-A (`draft-mtp`, `n = 2 -> 3 -> 4 -> 2`)

| Arm | 33K code tg | 260K code tg | 33K copy tg | 260K copy tg | Greedy tg | Peak VRAM |
|---|---:|---:|---:|---:|---:|---:|
| `mtp-n2-1` (ctl) | 128.00 | 118.48 | 164.47 | 134.29 | 143.2 | 21,495 MiB |
| `mtp-n3` | 114.43 | 104.02 | 121.29 | 118.13 | 106.3 | 21,510 MiB |
| `mtp-n4` | 121.36 | 90.86 | 121.14 | 112.56 | 84.4 | 21,558 MiB |
| `mtp-n2-2` (ctl) | 140.37 | 120.35 | 137.48 | 125.13 | 143.4 | 21,501 MiB |
| **`n=2` mean** | **134.19** | **119.42** | **150.98** | **129.71** | **143.3** | 21,498 MiB |

- `n=2` beats both `n=3` (-14.7% / -12.9% code, -19.7% / -8.9% copy) and `n=4` (-9.6% / -23.9% code,
  -19.8% / -13.2% copy) across every cell. **Kept**: `--spec-draft-n-max 2` (locally verified).

### 4b. N-gram stacking A-B-A at `n=2`

| Arm (`--spec-type`) | 33K code tg | 260K code tg | 33K copy tg | 260K copy tg | Idle / Peak VRAM |
|---|---:|---:|---:|---:|---:|
| `ngram-ctl-1` (`draft-mtp`) | 141.32 | 119.22 | 140.48 | 132.38 | 20,812 / 21,497 MiB |
| `draft-mtp,ngram-map-k4v` | 137.21 | 112.09 (-5.4%) | 119.27 (-11.7%) | **260.29 (+96.8%)** | 20,807 / 21,555 MiB |
| `ngram-simple,draft-mtp` | 134.53 | 111.80 (-5.7%) | 126.34 (-6.5%) | **258.92 (+95.7%)** | 20,807 / 21,690 MiB |
| `ngram-ctl-2` (`draft-mtp`) | 133.88 | 117.83 | 129.68 | 132.18 | 20,803 / 21,981 MiB |
| **Control mean** | **137.60** | **118.53** | **135.08** | **132.28** | — |

- Greedy parity: **1 unique output across all 8 arms** (174 chars, byte-identical).
- On 260K verbatim copy (where the target markdown table is present in the repeated corpus), both
  n-gram stackings double throughput (`mean len 7.5–16.9`, 259–260 tok/s) at 0 idle VRAM delta.
- However, on 260K novel code both read -5.4% / -5.7% below both controls on raw median (failing the
  pre-set ≤2% novel-cost gate; step-time decomposition shows 260K novel `ms/step` is flat at 17.93 vs.
  18.12 ms/step for `map-k4v` vs. control, so temperature-1.0 acceptance variance dominates 260K code,
  whereas 33K non-matching copy shows a genuine misfire cost on `map-k4v`: 365 drafted / 38.9%
  acceptance, 19.8 vs. 16.0 ms/step).
- **Not adopted** in the default `262k` profile; `draft-mtp` `n=2` stays default.

## Files

- `raw/conditions.txt` — pre-arm host `pgrep`, `power1_cap`, `free -h`, and desktop VRAM checks.
- `raw/sidecache_qwen4.py`, `raw/cache-ram/*` — `--cache-ram 6144` A→B→A test and server log.
- `raw/startup_bench.py`, `raw/startup/*` — startup time A-B-C-A test and logs.
- `raw/run_ubatch_sweep.sh`, `raw/ubatch/*` — balanced `-ub`/`-b` sweep and `ub4096-needles` run.
- `raw/run_spec_arm.sh`, `raw/spec/*` — MTP `n` and n-gram stacking A-B-A runs, greedy parity JSONs,
  and server logs.
