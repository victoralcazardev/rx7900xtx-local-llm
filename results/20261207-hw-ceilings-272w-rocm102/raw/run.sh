#!/usr/bin/env bash
# Build and run hw_ceilings.hip on the RX 7900 XTX at its 272 W cap under ROCM_PATH (default /opt/rocm).
#
# usage (from the repo root):
#   systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- \
#     env IA_BENCH_INHIBITED=1 LOCAL_MANIFEST=local.linux.toml ROCM_PATH=/path/to/rocm-10.2 \
#     bash results/20261207-hw-ceilings-272w-rocm102/raw/run.sh [OUT_JSON]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"
rocm="${ROCM_PATH:-/opt/rocm}"

[[ "${IA_BENCH_INHIBITED:-}" == 1 ]] || {
  echo "run.sh: run under systemd-inhibit with IA_BENCH_INHIBITED=1 (bench/README.md)" >&2; exit 2; }
if pgrep -x "llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite" >/dev/null; then
  echo "run.sh: an inference server is running (pgrep -x); stop it first" >&2; exit 3
fi

export TMPDIR="${TMPDIR:-/tmp}"
mkdir -p "$TMPDIR"
BIN="$TMPDIR/hw_ceilings"

"$rocm/bin/hipcc" -O3 --offload-arch=gfx1100 -Wl,-rpath,"$rocm/lib" \
  "$here/hw_ceilings.hip" -L"$rocm/lib" -lrocblas -o "$BIN"

exec python3 - "$repo" "${1:-$here/measurements.json}" "$rocm" "$BIN" <<'PY'
import json, os, pathlib, subprocess, sys, threading, time

repo = pathlib.Path(sys.argv[1])
out_path = pathlib.Path(sys.argv[2])
rocm = pathlib.Path(sys.argv[3]).resolve()
BIN = sys.argv[4]

sys.path[:0] = [str(repo / "scripts"), str(repo / "bench")]
import manifest  # noqa: E402
from depth_bench import power_cap_snapshot  # noqa: E402

env = dict(os.environ)
if rocm == pathlib.Path("/opt/rocm").resolve():
    hip_lib = manifest.load().hip_runtime_lib
    expected_dir = hip_lib.parent.resolve() if hip_lib else (rocm / "lib")
    if hip_lib:
        env["LD_LIBRARY_PATH"] = f"{hip_lib.parent.resolve()}:{rocm / 'lib'}"
else:
    env["LD_LIBRARY_PATH"] = f"{rocm / 'lib'}"
    expected_dir = (rocm / "lib").resolve()

ldd = subprocess.run(["ldd", BIN], env=env, capture_output=True, text=True, check=True).stdout
line = next((l for l in ldd.splitlines() if "libamdhip64.so.7 =>" in l), "")
got = line.split("=>")[1].split("(")[0].strip() if line else ""
verified = bool(got) and pathlib.Path(got).resolve().parent == expected_dir
if not verified:
    sys.exit(f"run.sh: libamdhip64.so.7 resolves to {got or 'nothing'}, expected inside {expected_dir}")
hipcc_ver = subprocess.run([str(rocm / "bin" / "hipcc"), "--version"], capture_output=True, text=True, check=True).stdout.splitlines()[0]

dev = manifest.gpu_device()
if dev is None:
    sys.exit("run.sh: no amdgpu device in sysfs")
hwmon = next(dev.glob("hwmon/hwmon*"))
labels = {(hwmon / f"temp{i}_label").read_text().strip(): i for i in (1, 2, 3)
          if (hwmon / f"temp{i}_label").exists()}


def temp_c(label):
    return int((hwmon / f"temp{labels[label]}_input").read_text()) / 1000


def active_mhz(name):
    for line in (dev / name).read_text().splitlines():
        if line.rstrip().endswith("*"):
            return int(line.split()[1].rstrip("Mhz"))
    return None


cap = power_cap_snapshot()
cap_w = next((c["power1_cap_w"] for c in cap["cards"] if c["path"].startswith(f"{dev}/")), None)
if cap_w is None or cap_w > 275:
    sys.exit(f"run.sh: power1_cap is {cap_w} W; set 272 W first (docs/sop/power-cap.md)")

before = dict(edge_c=temp_c("edge"), hotspot_c=temp_c("junction"))
peak = dict(hotspot_c=before["hotspot_c"], sclk_mhz=0, mclk_mhz=0)
proc = subprocess.Popen([BIN], env=env, stdout=subprocess.PIPE, text=True)
stop = threading.Event()
sample_error = []


def sample():
    try:
        while not stop.is_set():
            peak["hotspot_c"] = max(peak["hotspot_c"], temp_c("junction"))
            peak["sclk_mhz"] = max(peak["sclk_mhz"], active_mhz("pp_dpm_sclk") or 0)
            peak["mclk_mhz"] = max(peak["mclk_mhz"], active_mhz("pp_dpm_mclk") or 0)
            if peak["hotspot_c"] >= 100:
                proc.send_signal(2)
            time.sleep(0.1)
    except Exception as e:
        sample_error.append(repr(e))
        proc.send_signal(2)


th = threading.Thread(target=sample, daemon=True)
th.start()
try:
    stdout, _ = proc.communicate(timeout=600)
except subprocess.TimeoutExpired:
    proc.send_signal(2)
    try:
        proc.wait(timeout=60)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()
    stop.set()
    sys.exit("run.sh: hw_ceilings timed out after 600 s and was stopped")
stop.set()
th.join()
if sample_error:
    sys.exit(f"run.sh: telemetry sampling failed ({sample_error[0]}); run aborted")
if proc.returncode != 0 or peak["hotspot_c"] >= 100:
    sys.exit(f"run.sh: hw_ceilings failed (exit {proc.returncode}, peak hotspot {peak['hotspot_c']} C)")
res = json.loads(stdout)
res.update(
    date=time.strftime("%Y-%m-%d"),
    rocm_root_name=rocm.name,
    hipcc_version=hipcc_ver,
    libamdhip64_soname=pathlib.Path(got).name,
    inhibited=os.environ.get("IA_BENCH_INHIBITED") == "1",
    sysfs_pci_bus_id=dev.resolve().name,
    pci_match=dev.resolve().name.lower() == res["hip_pci_bus_id"].lower(),
    power1_cap_w=cap_w,
    hip_runtime_verified=verified,
    before=before,
    after=dict(edge_c=temp_c("edge"), hotspot_c=temp_c("junction")),
    peak_hotspot_c=peak["hotspot_c"],
    peak_sclk_mhz=peak["sclk_mhz"],
    peak_mclk_mhz=peak["mclk_mhz"],
    conventions=dict(
        read_only_gbs="N / t, decimal GB/s, float4 read-only reduction (decode metric)",
        d2d_bus_gbs="2 * N / t, read + write traffic of hipMemcpyAsync D2D (cross-check only)",
        tflops="2 * n^3 / t, rocblas_gemm_ex, f32 compute (prefill-only)",
        dispatch_us="median per-kernel time over 1,000 empty kernels",
        reps="warm-up then median of 20 (bandwidth), 15 (GEMM), 11 (dispatch) timed reps"),
)
out_path.parent.mkdir(parents=True, exist_ok=True)
out_path.write_text(json.dumps(res, indent=2) + "\n")
print(json.dumps(res, indent=2))
PY
