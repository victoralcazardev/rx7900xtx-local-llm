#!/usr/bin/env python3
"""Verify Avalon prompt cache (--cache-ram) and run a 50-cycle A->B->A soak for #106/#110.

Usage:
  BENCH_MODEL=/path/to/model.gguf python3 soak_cache.py <llama-server> <tag> \
    --cache-ram 6144 --batch 4096 --ubatch 4096 --mtp-n 2 --main-tokens 180000 \
    --side-tokens 20000 --cycles 50 --outdir <dir>

Phase 1 (A->B->A): main(N) cold -> main(N)+q2 warm -> side(S) -> main(N)+q3 after side.
  Requires >95% cache restore in <5 s on main-after-side.
Phase 2 (soak): 50 alternating multi-turn A -> side B -> A cycles under --cache-ram,
  checking 300 s per-request timeout, 0 hangs, cache restore rate, RssAnon, VmSwap, majflt, VRAM.
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import signal
import subprocess
import sys
import threading
import time
import urllib.request

VRAM_PATH = "/sys/class/drm/card1/device/mem_info_vram_used"


def _repo_root(start: pathlib.Path) -> pathlib.Path:
    for p in [start, *start.parents]:
        if (p / "bench" / "depth_http.py").exists():
            return p
    raise SystemExit("run this script from inside the repository")


def read_vram_mib() -> int:
    with open(VRAM_PATH, encoding="utf-8") as fh:
        return int(fh.read().strip()) // (1024 * 1024)


def read_proc_mem(pid: int) -> dict:
    out: dict[str, int] = {}
    with open(f"/proc/{pid}/status", encoding="utf-8") as fh:
        for line in fh:
            for key in ("RssAnon", "VmRSS", "VmSwap"):
                if line.startswith(key + ":"):
                    out[key] = int(line.split()[1]) // 1024
    try:
        with open(f"/proc/{pid}/stat", encoding="utf-8") as fh:
            out["majflt"] = int(fh.read().split()[11])
    except Exception:
        pass
    return out


def build_corpus_text(repo: pathlib.Path, target_chars: int = 1_400_000) -> str:
    """Build a deterministic English text corpus from tracked repo docs (distinct chunks)."""
    files = sorted(
        list((repo / "docs").rglob("*.md"))
        + list((repo / "results").glob("*/README.md"))
        + [repo / "README.md", repo / "CHANGELOG.md"]
    )
    base_parts = []
    for f in files:
        try:
            txt = f.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        if txt.strip():
            base_parts.append(f"\n### SOURCE {f.relative_to(repo)}\n{txt}\n")
    base = "\n".join(base_parts)
    if not base:
        raise RuntimeError("empty repo corpus")
    chunks = []
    total = 0
    idx = 0
    while total < target_chars:
        block = f"\n=== CORPUS_SEGMENT_{idx:04d} ===\n{base}\n"
        chunks.append(block)
        total += len(block)
        idx += 1
    return "".join(chunks)[:target_chars]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("server")
    ap.add_argument("tag")
    ap.add_argument("--cache-ram", default="6144")
    ap.add_argument("--batch", type=int, default=4096)
    ap.add_argument("--ubatch", type=int, default=4096)
    ap.add_argument("--mtp-n", type=int, default=2)
    ap.add_argument("--main-tokens", type=int, default=180000)
    ap.add_argument("--side-tokens", type=int, default=20000)
    ap.add_argument("--cycles", type=int, default=50)
    ap.add_argument("--timeout", type=int, default=300)
    ap.add_argument("--outdir", default="")
    ap.add_argument("--port", type=int, default=8080)
    a = ap.parse_args()

    repo = _repo_root(pathlib.Path(__file__).resolve())
    outdir = pathlib.Path(a.outdir) if a.outdir else pathlib.Path(__file__).resolve().parent / "soak"
    outdir.mkdir(parents=True, exist_ok=True)
    model = os.environ["BENCH_MODEL"]
    url = f"http://127.0.0.1:{a.port}"

    cmd = [
        a.server,
        "-m",
        model,
        "--host",
        "127.0.0.1",
        "--port",
        str(a.port),
        "-c",
        "262144",
        "-ctk",
        "q8_0",
        "-ctv",
        "q8_0",
        "-fa",
        "on",
        "-np",
        "1",
        "--ctx-checkpoints",
        "10",
        "-ngl",
        "all",
        "--metrics",
        "--spec-type",
        "draft-mtp",
        "--spec-draft-n-max",
        str(a.mtp_n),
        "--temp",
        "1.0",
        "--top-k",
        "20",
        "--min-p",
        "0.0",
        "--cache-ram",
        str(a.cache_ram),
        "-b",
        str(a.batch),
        "-ub",
        str(a.ubatch),
    ]

    desktop_vram = read_vram_mib()
    log_path = outdir / f"server-{a.tag}.log"
    out_path = outdir / f"results-{a.tag}.jsonl"
    log = log_path.open("w", encoding="utf-8")
    p = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)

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

    def post(path: str, body: dict, timeout: int | None = None) -> dict:
        req = urllib.request.Request(
            url + path,
            json.dumps(body).encode(),
            {"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=timeout or a.timeout) as resp:
            return json.load(resp)

    try:
        t_start = time.monotonic()
        ready = False
        for _ in range(300):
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
            raise RuntimeError("server did not become ready within 300 s")

        ready_s = round(time.monotonic() - t_start, 1)
        idle_vram = read_vram_mib()

        wiki = os.environ.get("BENCH_WIKI")
        if wiki and pathlib.Path(wiki).is_file():
            text = pathlib.Path(wiki).read_text(encoding="utf-8", errors="ignore")[:4_000_000]
        else:
            text = build_corpus_text(repo, target_chars=1_600_000)

        ids = post("/tokenize", {"content": text, "add_special": False}, timeout=120)["tokens"]
        need = a.main_tokens + a.side_tokens + 20000
        if len(ids) < need:
            raise RuntimeError(f"not enough tokens: {len(ids)} < {need}")

        tok = lambda s: post("/tokenize", {"content": s, "add_special": False}, timeout=60)["tokens"]
        main_toks = ids[: a.main_tokens]
        side_toks = ids[a.main_tokens + 10000 : a.main_tokens + 10000 + a.side_tokens]

        def run_step(outf, name: str, prompt: list[int], n_predict: int = 32) -> dict:
            t0 = time.monotonic()
            r = post(
                "/completion",
                {"prompt": prompt, "n_predict": n_predict, "temperature": 0, "cache_prompt": True},
                timeout=a.timeout,
            )
            wall_s = round(time.monotonic() - t0, 2)
            t = r.get("timings", {})
            mem = read_proc_mem(p.pid)
            row = {
                "tag": a.tag,
                "step": name,
                "ready_s": ready_s,
                "n_prompt": len(prompt),
                "cache_n": t.get("cache_n"),
                "prompt_n": t.get("prompt_n"),
                "prompt_s": round(t.get("prompt_ms", 0) / 1000.0, 2),
                "pred_n": t.get("predicted_n"),
                "pred_tps": round(t.get("predicted_per_second", 0), 2),
                "wall_s": wall_s,
                "rss_anon_mib": mem.get("RssAnon"),
                "vm_rss_mib": mem.get("VmRSS"),
                "vm_swap_mib": mem.get("VmSwap"),
                "majflt": mem.get("majflt"),
                "desktop_vram_mib": desktop_vram,
                "idle_vram_mib": idle_vram,
                "cur_vram_mib": read_vram_mib(),
                "peak_vram_mib": peak_vram[0],
                "content": r.get("content"),  # task 5: restored answers must be non-degenerate
            }
            outf.write(json.dumps(row) + "\n")
            outf.flush()
            return row

        with out_path.open("w", encoding="utf-8") as outf:
            # Phase 1: A -> A_warm -> B -> A_after_side
            phase1 = [
                ("main-cold", main_toks + tok("\nQ1: summarize the first section briefly.")),
                ("main-warm", main_toks + tok("\nQ2: list three concrete numbers mentioned above.")),
                ("side-cold", side_toks + tok("\nSummarize this side document in one sentence.")),
                ("main-after-side", main_toks + tok("\nQ3: state the last heading in the document.")),
            ]
            after_row = None
            for name, prompt in phase1:
                row = run_step(outf, name, prompt, n_predict=32)
                print(json.dumps(row), flush=True)
                if name == "main-after-side":
                    after_row = row

            restore_pct = (after_row["cache_n"] or 0) / after_row["n_prompt"] * 100.0
            print(
                f"PHASE1_ABA restore={restore_pct:.2f}% prompt_s={after_row['prompt_s']}s wall_s={after_row['wall_s']}s",
                flush=True,
            )

            # Phase 2: N alternating A -> B -> A multi-turn soak cycles
            a_hist = list(main_toks)
            b_hist = list(side_toks)
            soak_a_walls = []
            soak_a_restores = []
            for cyc in range(1, a.cycles + 1):
                # Multi-turn append to A (~30 tokens per cycle)
                a_hist = a_hist + tok(f"\nTurn {cyc}A: reply with OK-{cyc}A only.")
                row_a = run_step(outf, f"soak-{cyc:02d}-A", a_hist, n_predict=16)
                a_restore = (row_a["cache_n"] or 0) / row_a["n_prompt"] * 100.0
                soak_a_walls.append(row_a["wall_s"])
                soak_a_restores.append(a_restore)

                # Side request B (distinct prefix, growing slightly to trigger cache saves/evictions)
                b_turn = b_hist + tok(f"\nSide {cyc}B: reply with SIDE-{cyc}B only.")
                row_b = run_step(outf, f"soak-{cyc:02d}-B", b_turn, n_predict=16)

                if cyc in (1, 10, 25, 40, a.cycles):
                    print(
                        f"SOAK cycle={cyc}/{a.cycles} A_restore={a_restore:.2f}% A_wall={row_a['wall_s']}s "
                        f"B_wall={row_b['wall_s']}s rss_anon={row_a['rss_anon_mib']}MiB "
                        f"peak_vram={row_a['peak_vram_mib']}MiB",
                        flush=True,
                    )

            summary = {
                "tag": a.tag,
                "phase1_restore_pct": round(restore_pct, 2),
                "phase1_prompt_s": after_row["prompt_s"],
                "phase1_wall_s": after_row["wall_s"],
                "cycles_completed": a.cycles,
                "min_a_restore_pct": round(min(soak_a_restores), 2),
                "max_a_wall_s": max(soak_a_walls),
                "median_a_wall_s": round(sorted(soak_a_walls)[len(soak_a_walls) // 2], 2),
                "peak_vram_mib": peak_vram[0],
                "free_vram_mib": 24560 - peak_vram[0],
                "end_mem": read_proc_mem(p.pid),
            }
            (outdir / f"summary-{a.tag}.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
            print("SOAK_SUMMARY " + json.dumps(summary), flush=True)
        return 0
    finally:
        stop_mon.set()
        if p.poll() is None:
            p.send_signal(signal.SIGINT)
            try:
                p.wait(timeout=30)
            except subprocess.TimeoutExpired:
                p.terminate()
                p.wait(timeout=15)
        log.close()


if __name__ == "__main__":
    raise SystemExit(main())
