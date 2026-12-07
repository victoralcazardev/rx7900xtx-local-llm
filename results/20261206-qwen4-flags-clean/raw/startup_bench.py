#!/usr/bin/env python3
"""Benchmark Avalon startup time (ready_s) and first-request latency/coherence.

Tests (A) default, (B) --no-warmup, (C) --no-warmup -lm mmap, (A2) default control,
all with MTP enabled and --cache-ram 6144.
"""
import json
import os
import signal
import subprocess
import sys
import threading
import time
import urllib.request

VRAM_PATH = "/sys/class/drm/card1/device/mem_info_vram_used"
POWER_GLOB = "/sys/class/drm/card1/device/hwmon"


def read_vram_mib() -> int:
    with open(VRAM_PATH, encoding="utf-8") as fh:
        return int(fh.read().strip()) // (1024 * 1024)


def run_arm(srv: str, model: str, outdir: str, name: str, extra: list[str], port: int = 8080) -> dict:
    url = f"http://127.0.0.1:{port}"
    cmd = [
        srv, "-m", model, "--host", "127.0.0.1", "--port", str(port),
        "-c", "262144", "-ctk", "q8_0", "-ctv", "q8_0",
        "-fa", "on", "-np", "1", "--ctx-checkpoints", "10", "-ngl", "all", "--metrics",
        "--spec-type", "draft-mtp", "--spec-draft-n-max", "2",
        "--temp", "1.0", "--top-k", "20", "--min-p", "0.0",
        "--cache-ram", "6144",
    ] + extra
    env = os.environ.copy()
    eng_dir = os.path.dirname(os.path.abspath(srv))
    env["LD_LIBRARY_PATH"] = f"{eng_dir}:{env['LD_LIBRARY_PATH']}" if env.get("LD_LIBRARY_PATH") else eng_dir

    desktop_vram = read_vram_mib()
    log_path = os.path.join(outdir, f"server-{name}.log")
    log = open(log_path, "w", encoding="utf-8")
    t0 = time.monotonic()
    p = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT, env=env)

    peak_vram = [desktop_vram]
    stop_mon = threading.Event()

    def monitor() -> None:
        while not stop_mon.is_set():
            try:
                v = read_vram_mib()
                if v > peak_vram[0]:
                    peak_vram[0] = v
            except Exception:
                pass
            time.sleep(0.5)

    mon = threading.Thread(target=monitor, daemon=True)
    mon.start()

    def post(path: str, body: dict, timeout: int = 600) -> dict:
        req = urllib.request.Request(
            url + path,
            json.dumps(body).encode(),
            {"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.load(resp)

    try:
        ready = False
        for _ in range(3000):
            if p.poll() is not None:
                raise RuntimeError(f"arm {name}: server exited early with {p.returncode}")
            try:
                with urllib.request.urlopen(url + "/health", timeout=1) as resp:
                    if json.load(resp).get("status") == "ok":
                        ready = True
                        break
            except Exception:
                pass
            time.sleep(0.2)
        if not ready:
            raise RuntimeError(f"arm {name}: not ready within 600 s")
        ready_s = round(time.monotonic() - t0, 2)
        idle_vram = read_vram_mib()

        t_req1 = time.monotonic()
        r1 = post("/v1/chat/completions", {
            "messages": [{"role": "user", "content": "What is 17 * 23? Answer with the number and one short sentence."}],
            "max_tokens": 64,
            "temperature": 0.0,
            "chat_template_kwargs": {"enable_thinking": False},
        })
        req1_wall_s = round(time.monotonic() - t_req1, 2)
        t1 = r1.get("timings", {})
        c1 = (r1["choices"][0]["message"].get("content") or "").strip()

        t_req2 = time.monotonic()
        r2 = post("/v1/chat/completions", {
            "messages": [{"role": "user", "content": "Reply with the capital of France in one word."}],
            "max_tokens": 16,
            "temperature": 0.0,
            "chat_template_kwargs": {"enable_thinking": False},
        })
        req2_wall_s = round(time.monotonic() - t_req2, 2)
        t2 = r2.get("timings", {})
        c2 = (r2["choices"][0]["message"].get("content") or "").strip()

        return {
            "arm": name,
            "extra": extra,
            "ready_s": ready_s,
            "req1_wall_s": req1_wall_s,
            "req1_prompt_ms": round(t1.get("prompt_ms", 0), 1),
            "req1_eval_ms": round(t1.get("predicted_ms", 0), 1),
            "req1_tg": round(t1.get("predicted_per_second", 0), 2),
            "req1_content": c1,
            "req2_wall_s": req2_wall_s,
            "req2_prompt_ms": round(t2.get("prompt_ms", 0), 1),
            "req2_eval_ms": round(t2.get("predicted_ms", 0), 1),
            "req2_content": c2,
            "desktop_vram_mib": desktop_vram,
            "idle_vram_mib": idle_vram,
            "peak_vram_mib": peak_vram[0],
        }
    finally:
        stop_mon.set()
        if p.poll() is None:
            p.send_signal(signal.SIGINT)
            try:
                p.wait(timeout=60)
            except subprocess.TimeoutExpired:
                p.terminate()
                p.wait(timeout=30)
        log.close()
        time.sleep(2.0)


def main() -> int:
    srv = sys.argv[1]
    model = os.environ["BENCH_MODEL"]
    outdir = sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    out_jsonl = os.path.join(outdir, "startup.jsonl")

    arms = [
        ("default-1", []),
        ("no-warmup", ["--no-warmup"]),
        ("no-warmup-mmap", ["--no-warmup", "-lm", "mmap"]),
        ("default-2", []),
    ]
    with open(out_jsonl, "w", encoding="utf-8") as fh:
        for name, extra in arms:
            row = run_arm(srv, model, outdir, name, extra)
            line = json.dumps(row)
            fh.write(line + "\n")
            fh.flush()
            print(line, flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
