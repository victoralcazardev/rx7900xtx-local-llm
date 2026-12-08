#!/usr/bin/env python3
"""Wave 3 Task 5: Fail-fast 262K probe of Project Maya v1.2.8 (maya-qwen4moe HIP, ROCm 10.2)
comparing default (MAYA_Q4_GPU_SCALE=off) vs experimental >80-CU MAYA_Q4_GPU_SCALE=on on RX 7900 XTX (96 CUs).

Required env: MAYA_EXE, MAYA_SRC, MODEL
Run under: systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- python3 <this>
"""
from __future__ import annotations

import json
import os
import pathlib
import signal
import subprocess
import sys
import time
import urllib.request

REPO = pathlib.Path(__file__).resolve().parents[3]
RAW = pathlib.Path(__file__).resolve().parent
VRAM_PATH = pathlib.Path("/sys/class/drm/card1/device/mem_info_vram_used")
CAP_PATH = next(pathlib.Path("/sys/class/drm/card1/device/hwmon").glob("hwmon*/power1_cap"))
PORT = 18081
SAMP = '{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'


def vram_mib() -> int:
    return int(VRAM_PATH.read_text().strip()) // (1024 * 1024)


def run_arm(label: str, scale: str) -> dict:
    cap = CAP_PATH.read_text().strip()
    if cap != "272000000":
        raise SystemExit(f"ABORT: power1_cap={cap} != 272000000")
    base_vram = vram_mib()
    cfg = {
        "exe": os.environ["MAYA_EXE"],
        "backend": "hip",
        "gpu": [0],
        "args": [
            "--serve", "--model", os.environ["MODEL"],
            "--max-context", "262144", "--kv", "q8",
            "--backend", "hip", "--ignore-cal", "--drafting", "mtp",
        ],
        "cwd": os.environ["MAYA_SRC"],
        "tokenizer": str(REPO / "_tmp/maya-q4-bench/tokenizer"),
        "chat_template": str(REPO / "_tmp/maya-q4-bench/tokenizer/chat_template.jinja"),
        "model_name": "qwen4-35b-a3b",
        "port": PORT,
        "sampling": {"temperature": 1.0, "top_p": 0.95, "top_k": 20, "min_p": 0.0},
        "reasoning_effort": "high",
        "lib_dirs": [os.environ["ROCM_LIB"]],
        "env": {
            "MAYA_Q4_SLOT_KEEP": "1",
            "MAYA_Q4_SLOT_FILE": str(pathlib.Path(os.environ.get("TMPDIR", "/tmp")) / "maya-v128-bench.q4slots"),
            "MAYA_Q4_SLOT_FILE_MIB": "0",
            "MAYA_Q4_GPU_SCALE": scale,
        },
    }
    cfg_path = REPO / "_tmp" / f"maya-v128-{label}.json"
    cfg_path.write_text(json.dumps(cfg, indent=2), encoding="utf-8")
    srv_log = RAW / f"{label}.server.log"

    env = {**os.environ, "PYTHONPATH": os.environ["MAYA_SRC"], "LD_LIBRARY_PATH": os.environ["ROCM_LIB"]}
    fh = srv_log.open("w", encoding="utf-8")
    proc = subprocess.Popen(
        [sys.executable, "-m", "serve.server", "--engine", "maya", "--config", str(cfg_path), "--port", str(PORT)],
        cwd=os.environ["MAYA_SRC"],
        env=env,
        stdout=fh,
        stderr=subprocess.STDOUT,
    )
    peak_vram = base_vram
    out_jsonl = RAW / f"{label}.prose.jsonl"
    out_jsonl.unlink(missing_ok=True)
    res: dict = {"label": label, "scale": scale, "desktop_vram_MiB": base_vram, "power1_cap": cap}
    try:
        t0 = time.monotonic()
        ready = False
        while time.monotonic() - t0 < 180:
            peak_vram = max(peak_vram, vram_mib())
            if proc.poll() is not None:
                break
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{PORT}/health", timeout=2) as r:
                    if r.status == 200:
                        ready = True
                        break
            except Exception:
                pass
            time.sleep(1)
        res["ready_s"] = round(time.monotonic() - t0, 1)
        res["ready"] = ready
        if not ready:
            return res

        # 33K prose probe (2 reps)
        p = subprocess.run(
            [
                sys.executable, str(REPO / "bench/depth_http.py"), str(PORT),
                "--depths", "26938", "--gen", "256", "--repeats", "2",
                "--chars-per-token", "3.4", "--timing-mode", "timings",
                "--sampling", SAMP, "--label", label, "--out", str(out_jsonl),
            ],
            capture_output=True, text=True, timeout=300,
        )
        peak_vram = max(peak_vram, vram_mib())
        res["rc_33k"] = p.returncode
        rows = [json.loads(l) for l in out_jsonl.read_text().splitlines() if l.strip()] if out_jsonl.exists() else []
        res["rows_33k"] = rows
        # Fail-fast: only run 259K if 33K beats 115 tg and 3500 pp (Avalon bd30fae5f is 130.6 tg / 4778 pp)
        if rows and rows[0]["tg"] >= 115.0 and rows[0]["pp"] >= 3500.0 and rows[0]["loops"] == 0:
            p2 = subprocess.run(
                [
                    sys.executable, str(REPO / "bench/depth_http.py"), str(PORT),
                    "--depths", "207500", "--gen", "256", "--repeats", "2",
                    "--chars-per-token", "3.4", "--timing-mode", "timings",
                    "--sampling", SAMP, "--label", label, "--out", str(out_jsonl),
                ],
                capture_output=True, text=True, timeout=600,
            )
            peak_vram = max(peak_vram, vram_mib())
            res["rc_259k"] = p2.returncode
            res["rows_all"] = [json.loads(l) for l in out_jsonl.read_text().splitlines() if l.strip()]
        else:
            res["early_stop"] = "33K clearly trails Avalon bd30fae5f (4,778 pp / 130.6 tg)"
        res["peak_vram_MiB"] = peak_vram
        res["free_vram_MiB"] = 24560 - peak_vram
    finally:
        if proc.poll() is None:
            proc.send_signal(signal.SIGINT)
            try:
                proc.wait(timeout=30)
            except subprocess.TimeoutExpired:
                proc.terminate()
                proc.wait(timeout=10)
        fh.close()
        time.sleep(2)
    return res


def main() -> None:
    RAW.mkdir(parents=True, exist_ok=True)
    summary = []
    for label, scale in (("maya-v128-default", "off"), ("maya-v128-scale-on", "on")):
        r = run_arm(label, scale)
        summary.append(r)
        print(json.dumps(r), flush=True)
    (RAW / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
