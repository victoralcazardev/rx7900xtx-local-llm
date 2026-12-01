"""Passive GPU thermal/VRAM logger to run next to a long llama-server session.

Read-only: reads amdgpu sysfs sensors and GET /slots; never writes sysfs,
never sends inference. One CSV row per sample on stdout (redirect to a file).
Timestamps are UTC ISO so rows align with the server log start time.
With --pid, rss_anon_mib is the RssAnon of the llama-server process: the pid itself or, when it is a
wrapper (launch.py runs systemd-inhibit), its first llama-server descendant; empty when unreadable.
Rows crossing the safety gate (junction >104 C, mem >105 C, VRAM free <300 MiB)
get flag=HOT/VRAM and a line on stderr; nothing is stopped automatically.

Started automatically by scripts/launch.py (log: <server log>.gpu.csv, stops with the server).
Manual usage:
    python3 scripts/gpu_watch.py [--interval 5] [--count N] [--port 8080] [--pid PID] > _tmp/logs/gpu-watch.csv
"""
from __future__ import annotations

import argparse
import datetime
import json
import os
import pathlib
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from manifest import gpu_device  # noqa: E402

LIMITS = {"junction": 104.0, "mem": 105.0, "vram_free_mib": 300}
# Columns after `flag` were appended later (clock/voltage under the power cap); keep the order stable.
FIELDS = ["utc", "edge_c", "junction_c", "mem_c", "power_w", "busy_pct",
          "vram_used_mib", "vram_free_mib", "processing", "flag",
          "sclk_mhz", "mclk_mhz", "vddgfx_mv", "rss_anon_mib"]
PROC = pathlib.Path("/proc")


def read(path: pathlib.Path) -> int | None:
    try:
        return int(path.read_text().strip())
    except (OSError, ValueError):
        return None


_SERVER_COMMS = ("llama-server", "nib", "maya-ik2")


def server_pid(pid: int, proc: pathlib.Path = PROC) -> int | None:
    """pid itself if it is a model server (llama-server/nib/maya-ik2), else its first matching descendant."""
    queue, seen = [pid], set()
    while queue:
        p = queue.pop(0)
        if p in seen:
            continue
        seen.add(p)
        try:
            comm = (proc / str(p) / "comm").read_text().strip()
            if comm.startswith(_SERVER_COMMS):
                return p
            for children in (proc / str(p) / "task").glob("*/children"):
                queue += [int(c) for c in children.read_text().split()]
        except (OSError, ValueError):
            continue
    return None


def rss_anon_mib(pid: int | None, proc: pathlib.Path = PROC) -> int | None:
    if pid is None:
        return None
    try:
        for line in (proc / str(pid) / "status").read_text().splitlines():
            if line.startswith("RssAnon:"):
                return int(line.split()[1]) // 1024  # kB
    except (OSError, ValueError, IndexError):
        pass
    return None


def processing(port: int) -> str:
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/slots", timeout=1) as r:
            return str(int(any(s.get("is_processing") for s in json.load(r))))
    except Exception:  # server down or /slots disabled
        return ""


def sample(dev: pathlib.Path, port: int, server: int | None = None) -> dict:
    hw = next(dev.glob("hwmon/hwmon*"))
    temps = {}
    for label in hw.glob("temp*_label"):
        value = read(hw / label.name.replace("_label", "_input"))
        temps[label.read_text().strip()] = value / 1000 if value is not None else None
    power = read(hw / "power1_average")
    sclk, mclk = read(hw / "freq1_input"), read(hw / "freq2_input")
    used, total = read(dev / "mem_info_vram_used"), read(dev / "mem_info_vram_total")
    free_mib = (total - used) // 2**20 if used is not None and total is not None else None
    flag = []
    if (temps.get("junction") or 0) > LIMITS["junction"] or (temps.get("mem") or 0) > LIMITS["mem"]:
        flag.append("HOT")
    if free_mib is not None and free_mib < LIMITS["vram_free_mib"]:
        flag.append("VRAM")
    return {
        "utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "edge_c": temps.get("edge"), "junction_c": temps.get("junction"), "mem_c": temps.get("mem"),
        "power_w": power / 1e6 if power is not None else None,
        "busy_pct": read(dev / "gpu_busy_percent"),
        "vram_used_mib": used // 2**20 if used is not None else None,
        "vram_free_mib": free_mib, "processing": processing(port), "flag": "+".join(flag),
        "sclk_mhz": sclk // 10**6 if sclk is not None else None,  # freq*_input is in Hz
        "mclk_mhz": mclk // 10**6 if mclk is not None else None,
        "vddgfx_mv": read(hw / "in0_input"),  # in0_input is in mV
        "rss_anon_mib": rss_anon_mib(server, PROC),
    }


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--interval", type=float, default=5.0)
    ap.add_argument("--count", type=int, default=0, help="stop after N samples (0 = forever)")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--pid", type=int, help="stop when this process exits")
    args = ap.parse_args()
    dev = gpu_device() or sys.exit("no amdgpu card with mem_info_vram_total found")
    print(",".join(FIELDS), flush=True)
    n, server = 0, None
    while (not args.count or n < args.count) and (not args.pid or os.path.exists(f"/proc/{args.pid}")):
        if args.pid and (server is None or not (PROC / str(server)).exists()):
            server = server_pid(args.pid)  # the server child may start after the wrapper, or restart
        row = sample(dev, args.port, server)
        print(",".join("" if row[k] is None else str(row[k]) for k in FIELDS), flush=True)
        if row["flag"]:
            print(f"gpu_watch {row['utc']} {row['flag']}: junction={row['junction_c']} "
                  f"mem={row['mem_c']} vram_free_mib={row['vram_free_mib']}", file=sys.stderr, flush=True)
        n += 1
        if not args.count or n < args.count:
            time.sleep(args.interval)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
