# RX 7900 XTX hardware ceilings at 272 W (2026-12-02)

**What:** the card's measured limits at the 272 W cap (read-only VRAM bandwidth, D2D copy, FP16/BF16 GEMM,
kernel dispatch latency), then a hand decode/prefill ceiling for the four configured Inkling-2-Mini and
Qwen3.8-27B setups. Conclusion and the per-setup table: [`docs/measurements/ceilings.md`](../../docs/measurements/ceilings.md).

**Conditions:** RX 7900 XTX (`gfx1100`, PCI `0000:0c:00.0`, HIP device 0 matches sysfs), `power1_cap` 272 W,
ROCm 10.1 `hipcc` + `rocBLAS`, Arch HIP runtime from `[build] hip_runtime_lib` (verified with `ldd`), no inference
server running, under `systemd-inhibit`. Hotspot 56 °C before, 75 °C peak, 61 °C after; peak `sclk` 3,093 MHz,
`mclk` 1,249 MHz.

```bash
LOCAL_MANIFEST=<your local*.toml> systemd-inhibit --what=sleep:idle --mode=block env IA_BENCH_INHIBITED=1 \
  bash results/20261202-hw-ceilings-272w/raw/run.sh
```

`raw/run.sh` builds [`raw/hw_ceilings.hip`](raw/hw_ceilings.hip) to `/tmp/hw_ceilings`, refuses to run without
`IA_BENCH_INHIBITED=1`, with a server up, above 275 W or at a 100 °C hotspot, and writes
[`raw/measurements.json`](raw/measurements.json).

## Hardware numbers

| Metric | Size | Value | Convention |
|---|---|---:|---|
| Read-only bandwidth | 1 GiB | **902.3 GB/s** | `N / t`, `float4` reduction (the decode number) |
| Read-only bandwidth | 512 MiB | 894.0 GB/s | same |
| Read-only bandwidth | 32 MiB | 798.9 GB/s | launch-bound (~42 µs kernel): not an Infinity Cache ceiling |
| D2D copy (bus traffic) | 1 GiB / 512 MiB | 776.2 / 789.3 GB/s | `2N / t`, cross-check only |
| FP16 GEMM | `4096^3` / `8192^3` | 106.3 / **117.2** TFLOPS | `rocblas_gemm_ex`, f32 compute, prefill only |
| BF16 GEMM | `4096^3` / `8192^3` | 97.7 / 115.9 TFLOPS | same |
| Dispatch, direct launch | 1,000 empty kernels | 2.54 µs/kernel | median of 11 |
| Dispatch, HIP graph replay | 1,000 empty kernels | 2.54 µs/kernel | no per-kernel saving at this size |

A second run the same day (after the guard fixes, written to a scratch path) gave 905.6 GB/s read-only and
115.2 TFLOPS FP16 at `8192^3` (peak hotspot 79 °C): within 0.4% and 1.7% of the table, the run-to-run noise.

Read-only bandwidth is 94% of the 960 GB/s spec. The cache bandwidth stays unmeasured, so the optimistic bound
below treats re-reads that could hit the cache as free.

## Hand ceiling check

Bytes per tensor group come from `scripts/gguf_bytes.py --alias <alias>` (exact block sizes, decimal GB).
Decode bytes per step = dense + output head + routed experts × expected union `1 - (1 - top_k/n_experts)^T`
for `T` verified tokens + KV read + drafter. Step time = bytes / 902.3 GB/s; tok/s = tokens per step / step time.

- **Inkling-2-Mini loop:** layers 6-17 (12 of 24) run 3 passes (`docs/models/inkling-2-mini.md`); per-layer
  bytes assumed uniform. Conservative: the 2 extra passes re-read those layers' dense bytes and expert union
  from VRAM. Optimistic: the extra passes cost nothing (cache).
- **KV:** global layers 17,408 B/token at `q8_0` (16,384 at `fp8`) × depth, plus a fixed 0.089 GB (0.084 at
  `fp8`) for 40 sliding-window (1,024) applications. Full KV is counted: Nib's page-sparse path reads less.
- **Nib DSpark:** a block drafter (block 8, `T = 8`), 0.73 GB read once per step; 2.16 tokens per step from
  [`20261129-inkling-engines`](../20261129-inkling-engines/README.md) at 250K, temperature 0.6 (Huihui's
  sampling uses 1.0, so its acceptance can differ).
- **Qwen3.8-27B MTP n=3:** verify reads all weights once; each of 3 drafts reads the MTP layer
  (dense / 65 = 0.169 GB) and the 0.715 GB output head; acceptance 0.72 → 3.16 tokens per step
  ([speculative.md](../../docs/measurements/speculative.md)); KV 29.7 KB/token (`q8_0/q5_1`) plus 0.48 GB
  recurrent state.
- **Prefill:** 117.2 TFLOPS / (2 × active params): Inkling 5.4B effective → 10,852 tok/s; Qwen3.8-27B
  (nominal 27B, dense) → 2,170 tok/s. Weights only, attention FLOPs excluded.

| Setup | Depth | GB/step (main + loop + KV + draft) | Decode ceiling tok/s [cons, opt] | Ratio | Actual | % of ceiling |
|---|---:|---|---|---:|---:|---|
| `inkling2-mini-huihui-nib` | 259K | 4.81 + 4.49 + 4.59 + 0.73 | [133.2, 192.3] | 1.44 | 98.0 | 51-74% |
| `inkling2-mini-unbound-nib` | 259K | 7.70 + 7.21 + 4.59 + 0.73 | [96.4, 149.7] | 1.55 | 116.4 | 78-121% |
| `inkling2-mini-unc-q8d` (maya, no drafter) | 131K | 2.19 + 1.69 + 2.23 + 0 | [147.6, 204.3] | 1.38 | 68.9 | 34-47% |
| `huihui-iq3s-mtp` | 64K | 11.70 + 0 + 2.43 + 2.65 | 169.9 (no loop) | 1.00 | 50.6 (essay) | 30% |

Actual decode: Nib rows from [`20261201-huihui-gsqrco-tintero-nib`](../20261201-huihui-gsqrco-tintero-nib/README.md),
maya from [`20261123-inkling-round`](../20261123-inkling-round/README.md) (the 128K row), Qwen3.8-27B from
[`docs/models/qwen38-27b.md`](../../docs/models/qwen38-27b.md).

**Correction (same day):** the `huihui-iq3s-mtp` row mixes an empty-context acceptance with a 64K
essay run, so its 30% is withdrawn; see [`ceilings.md`](../../docs/measurements/ceilings.md#parked-qwen38-27b-profile).

**Stage-2 gate:** every bound ratio is below 2.0, so all four setups go to `scripts/ceiling.py`. The Unbound
row above 100% shows the conservative byte model over-counts for that setup (Nib's page-sparse KV and
correlated expert routing across the 8 verified tokens); read it as a range, not a single efficiency.
