#!/usr/bin/env python3
"""T1 VRAM trace summary: peak total and free for one server session, plus a peak per phase.

Trace format written by run_arm.sh: "epoch vram_bytes" every second plus
"phase <name> <epoch> <vram_bytes>" markers around each phase.

usage: vram.py <label>.vram.txt
"""
from __future__ import annotations

import json
import pathlib
import sys

TOTAL = pathlib.Path("/sys/class/drm/card1/device/mem_info_vram_total")
MiB = 1 << 20


def main() -> None:
    path = pathlib.Path(sys.argv[1])
    samples: list[tuple[int, int]] = []
    marks: dict[str, int] = {}
    for line in path.read_text().splitlines():
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "phase":
            marks[parts[1]] = int(parts[2])
        elif len(parts) == 2:
            samples.append((int(parts[0]), int(parts[1])))
    total = int(TOTAL.read_text())
    peak_epoch, peak = max(samples, key=lambda s: s[1]) if samples else (0, 0)
    out = dict(samples=len(samples), card_total_MiB=total // MiB,
               baseline_MiB=samples[0][1] // MiB if samples else None,
               peak_MiB=peak // MiB, peak_GiB=round(peak / (1 << 30), 2),
               free_at_peak_MiB=(total - peak) // MiB, peak_epoch=peak_epoch, phases={})
    for name, start in marks.items():
        if not name.startswith("begin-"):
            continue
        phase = name[len("begin-"):]
        end = marks.get(f"end-{phase}")
        window = [v for (t, v) in samples if end is not None and start <= t <= end]
        if window:
            out["phases"][phase] = dict(peak_MiB=max(window) // MiB,
                                        free_at_peak_MiB=(total - max(window)) // MiB,
                                        seconds=end - start)
    print("vram " + json.dumps(out))


if __name__ == "__main__":
    main()
