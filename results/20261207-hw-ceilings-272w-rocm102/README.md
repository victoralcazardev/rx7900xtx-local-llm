# RX 7900 XTX hardware ceilings at 272 W on ROCm 10.2.0 (2026-12-07)

**What:** Re-measurement of the card's hardware limits at the 272 W cap after installing rootless ROCm 10.2.0
(`therock-dist-linux-gfx110X-all-10.2.0.tar.gz`, HIP `7.17.26434-0000000`), compared against the 2026-12-02 ROCm 10.1
baseline ([`20261202-hw-ceilings-272w`](../20261202-hw-ceilings-272w/README.md)). Owner doc:
[`docs/measurements/ceilings.md`](../../docs/measurements/ceilings.md).

**Conditions:** RX 7900 XTX (`gfx1100`, PCI `0000:0c:00.0`, HIP device 0 matches sysfs), `power1_cap` 272 W,
rootless ROCm 10.2.0 `hipcc` + `rocBLAS` + `libamdhip64.so.7` (verified via `ldd` inside the ROCm 10.2 `lib/` tree),
0 inference servers running, under `systemd-inhibit` + `bench/gpu_queue.sh`. Hotspot 56 °C before, 74 °C peak,
63 °C after; peak `sclk` 3,129 MHz, `mclk` 1,249 MHz.

```bash
systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- \
  env IA_BENCH_INHIBITED=1 LOCAL_MANIFEST=local.linux.toml ROCM_PATH=/path/to/rocm-10.2 \
  bash results/20261207-hw-ceilings-272w-rocm102/raw/run.sh \
       results/20261207-hw-ceilings-272w-rocm102/raw/measurements.json
```

## ROCm 10.2.0 vs. ROCm 10.1 delta

| Metric | Size | ROCm 10.1 (2026-12-02) | ROCm 10.2.0 (2026-12-07) | Delta |
|---|---|---:|---:|---:|
| Read-only bandwidth | 1 GiB | **902.3 GB/s** | **902.0 GB/s** | -0.03% |
| Read-only bandwidth | 512 MiB | 894.0 GB/s | 893.2 GB/s | -0.09% |
| Read-only bandwidth | 32 MiB | 798.9 GB/s | 799.7 GB/s | +0.10% |
| D2D copy (`2N / t`) | 1 GiB / 512 MiB | 776.2 / 789.3 GB/s | 792.9 / 800.8 GB/s | +2.2% / +1.5% |
| FP16 GEMM (`rocblas_gemm_ex`) | `4096^3` / `8192^3` | 106.3 / **117.2** TFLOPS | 107.2 / **116.5** TFLOPS | +0.8% / -0.6% |
| BF16 GEMM (`rocblas_gemm_ex`) | `4096^3` / `8192^3` | 97.7 / 115.9 TFLOPS | 101.3 / **118.2** TFLOPS | +3.7% / +2.0% |
| Dispatch, direct launch | 1,000 empty kernels | 2.54 µs/kernel | 2.52 µs/kernel | -0.8% |
| Dispatch, HIP graph replay | 1,000 empty kernels | 2.54 µs/kernel | 2.52 µs/kernel | -0.8% |

**Conclusion:** Read-only VRAM bandwidth (902.0 vs. 902.3 GB/s) and FP16 GEMM (116.5 vs. 117.2 TFLOPS) are
unchanged within run-to-run noise; BF16 GEMM (+2.0-3.7%) and D2D copy (+1.5-2.2%) ticked up slightly on ROCm 10.2.0.
Existing ceiling denominators remain valid. Raw data: [`raw/measurements.json`](raw/measurements.json).
