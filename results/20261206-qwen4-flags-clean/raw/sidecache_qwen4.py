#!/usr/bin/env python3
"""Verify Avalon prompt cache (--cache-ram) on Qwen4-35B-A3B under A -> B -> A side-request traffic.

Usage: sidecache_qwen4.py <llama-server> <tag> <cache_ram_mib> [main_tokens] [outdir]
Sequence: main(N) cold -> main(N)+q2 warm -> side(20K, different prefix) -> main(N)+q3.
Records timings, cache_n, RssAnon, and GPU VRAM (desktop, idle, peak).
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


def read_vram_mib() -> int:
    with open(VRAM_PATH, encoding="utf-8") as fh:
        return int(fh.read().strip()) // (1024 * 1024)


def read_proc_mem(pid: int) -> dict:
    out = {}
    with open(f"/proc/{pid}/status", encoding="utf-8") as fh:
        for line in fh:
            for key in ("RssAnon", "VmRSS", "VmSwap"):
                if line.startswith(key + ":"):
                    out[key] = int(line.split()[1]) // 1024
    return out


def main() -> int:
    srv, tag, cram = sys.argv[1], sys.argv[2], sys.argv[3]
    n_main = int(sys.argv[4]) if len(sys.argv) > 4 else 180000
    outdir = sys.argv[5] if len(sys.argv) > 5 else os.path.dirname(os.path.abspath(__file__))
    os.makedirs(outdir, exist_ok=True)

    model = os.environ["BENCH_MODEL"]
    wiki = os.environ["BENCH_WIKI"]
    port = int(os.environ.get("BENCH_PORT", "8080"))
    url = f"http://127.0.0.1:{port}"

    cmd = [
        srv, "-m", model, "--host", "127.0.0.1", "--port", str(port),
        "-c", "262144", "-ctk", "q8_0", "-ctv", "q8_0",
        "-fa", "on", "-np", "1", "--ctx-checkpoints", "10", "-ngl", "all", "--metrics",
        "--spec-type", "draft-mtp", "--spec-draft-n-max", "2",
        "--temp", "1.0", "--top-k", "20", "--min-p", "0.0",
        "--cache-ram", cram,
    ]
    env = os.environ.copy()
    eng_dir = os.path.dirname(os.path.abspath(srv))
    env["LD_LIBRARY_PATH"] = f"{eng_dir}:{env['LD_LIBRARY_PATH']}" if env.get("LD_LIBRARY_PATH") else eng_dir

    desktop_vram = read_vram_mib()
    log_path = os.path.join(outdir, f"server-{tag}.log")
    out_path = os.path.join(outdir, f"results-{tag}.jsonl")
    log = open(log_path, "w", encoding="utf-8")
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
            time.sleep(1.0)

    mon = threading.Thread(target=monitor, daemon=True)
    mon.start()

    def post(path: str, body: dict, timeout: int = 3600) -> dict:
        req = urllib.request.Request(
            url + path,
            json.dumps(body).encode(),
            {"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.load(resp)

    try:
        t_start = time.monotonic()
        ready = False
        for _ in range(600):
            if p.poll() is not None:
                raise RuntimeError(f"llama-server exited early with {p.returncode}")
            try:
                with urllib.request.urlopen(url + "/health", timeout=2) as resp:
                    if json.load(resp).get("status") == "ok":
                        ready = True
                        break
            except Exception:
                pass
            time.sleep(1.0)
        if not ready:
            raise RuntimeError("server did not become ready within 600 s")

        ready_s = round(time.monotonic() - t_start, 1)
        idle_vram = read_vram_mib()

        with open(wiki, encoding="utf-8") as fh:
            text = fh.read()
        ids = post("/tokenize", {"content": text[:4_000_000], "add_special": False})["tokens"]
        assert len(ids) > n_main + 60000, f"not enough tokens: {len(ids)}"
        q = lambda s: post("/tokenize", {"content": s, "add_special": False})["tokens"]

        main_toks = ids[:n_main]
        side_toks = ids[n_main + 20000:n_main + 40000]
        steps = [
            ("main-cold", main_toks + q("\nQ1: summarize the first paragraph.")),
            ("main-warm", main_toks + q("\nQ2: list three names.")),
            ("side", side_toks + q("\nSummarize this conversation.")),
            ("main-after-side", main_toks + q("\nQ3: what is the last word?")),
        ]

        rows = []
        with open(out_path, "w", encoding="utf-8") as outf:
            for name, prompt in steps:
                t0 = time.monotonic()
                r = post(
                    "/completion",
                    {"prompt": prompt, "n_predict": 32, "temperature": 0, "cache_prompt": True},
                )
                t = r.get("timings", {})
                mem = read_proc_mem(p.pid)
                row = {
                    "tag": tag,
                    "cache_ram": cram,
                    "step": name,
                    "ready_s": ready_s,
                    "n_prompt": len(prompt),
                    "cache_n": t.get("cache_n"),
                    "prompt_n": t.get("prompt_n"),
                    "prompt_s": round(t.get("prompt_ms", 0) / 1000.0, 2),
                    "wall_s": round(time.monotonic() - t0, 2),
                    "rss_anon_mib": mem.get("RssAnon"),
                    "vm_rss_mib": mem.get("VmRSS"),
                    "vm_swap_mib": mem.get("VmSwap"),
                    "desktop_vram_mib": desktop_vram,
                    "idle_vram_mib": idle_vram,
                    "cur_vram_mib": read_vram_mib(),
                    "peak_vram_mib": peak_vram[0],
                }
                rows.append(row)
                line = json.dumps(row)
                outf.write(line + "\n")
                outf.flush()
                print(line, flush=True)
        return 0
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


if __name__ == "__main__":
    raise SystemExit(main())
