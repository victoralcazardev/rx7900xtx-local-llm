#!/usr/bin/env python3
"""A->B->A prompt cache check (180K main + 20K side) against a running Avalon server.

Measures: cold main -> warm main (+q2) -> 20K side -> main (+q3) after side,
plus optional N extra alternating cycles to check for #106/#110 hangs under MoE cache.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import sys
import time
import urllib.request


def _repo_root(start: pathlib.Path) -> pathlib.Path:
    for p in [start, *start.parents]:
        if (p / "bench" / "depth_http.py").exists():
            return p
    raise SystemExit("run from inside repository")


def build_corpus(repo: pathlib.Path, target_chars: int = 1_400_000) -> str:
    files = sorted(
        list((repo / "docs").rglob("*.md"))
        + list((repo / "results").glob("*/README.md"))
        + [repo / "README.md", repo / "CHANGELOG.md"]
    )
    parts = []
    for f in files:
        try:
            txt = f.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        if txt.strip():
            parts.append(f"\n### SOURCE {f.relative_to(repo)}\n{txt}\n")
    base = "\n".join(parts)
    chunks, total, idx = [], 0, 0
    while total < target_chars:
        blk = f"\n=== CORPUS_SEGMENT_{idx:04d} ===\n{base}\n"
        chunks.append(blk)
        total += len(blk)
        idx += 1
    return "".join(chunks)[:target_chars]


def ask(port: int, messages: list[dict], timeout: int = 300) -> dict:
    body = {
        "messages": messages,
        "max_tokens": 16,
        "temperature": 0.0,
        "seed": 42,
        "chat_template_kwargs": {"enable_thinking": False},
    }
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        json.dumps(body).encode(),
        {"Content-Type": "application/json"},
    )
    t0 = time.monotonic()
    with urllib.request.urlopen(req, timeout=timeout) as r:
        res = json.load(r)
    wall = round(time.monotonic() - t0, 2)
    t = res.get("timings") or {}
    u = res.get("usage") or {}
    return {
        "wall_s": wall,
        "prompt_tokens": u.get("prompt_tokens"),
        "cache_n": t.get("cache_n", 0),
        "prompt_n": t.get("prompt_n"),
        "prompt_ms": round(t.get("prompt_ms", 0.0), 1),
        "pp": round(t.get("prompt_per_second", 0.0), 1),
        "tg": round(t.get("predicted_per_second", 0.0), 2),
        "finish": res["choices"][0].get("finish_reason"),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--main-chars", type=int, default=490000)
    ap.add_argument("--side-chars", type=int, default=55000)
    ap.add_argument("--cycles", type=int, default=3)
    ap.add_argument("--timeout", type=int, default=300)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    repo = _repo_root(pathlib.Path(__file__).resolve())
    text = build_corpus(repo, target_chars=max(a.main_chars + a.side_chars + 10000, 700000))
    nonce = time.time_ns()
    main_doc = f"MAIN_SESSION_{nonce}\n" + text[:a.main_chars]
    side_doc = f"SIDE_SESSION_{nonce}\n" + text[a.main_chars : a.main_chars + a.side_chars]

    rows = []
    def step(name: str, msgs: list[dict]) -> dict:
        r = ask(a.port, msgs, a.timeout)
        r["step"] = name
        pt = r["prompt_tokens"] or 1
        r["restore_pct"] = round(100.0 * (r["cache_n"] or 0) / pt, 2)
        rows.append(r)
        print(json.dumps(r), flush=True)
        return r

    step("main-cold", [{"role": "user", "content": main_doc + "\nReply OK."}])
    step("main-warm", [{"role": "user", "content": main_doc + "\nReply OK."}, {"role": "assistant", "content": "OK"}, {"role": "user", "content": "Say YES."}])
    step("side-1", [{"role": "user", "content": side_doc + "\nReply SIDE."}])
    r_after = step("main-after-side-1", [{"role": "user", "content": main_doc + "\nReply OK."}, {"role": "assistant", "content": "OK"}, {"role": "user", "content": "Say DONE."}])

    for c in range(2, a.cycles + 1):
        step(f"side-{c}", [{"role": "user", "content": side_doc + f"\nCycle {c}: reply SIDE."}])
        step(f"main-after-side-{c}", [{"role": "user", "content": main_doc + "\nReply OK."}, {"role": "assistant", "content": "OK"}, {"role": "user", "content": f"Cycle {c}: say DONE."}])

    out = pathlib.Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(json.dumps(x) for x in rows) + "\n", encoding="utf-8")
    ok = (r_after["restore_pct"] >= 95.0 and r_after["wall_s"] <= 15.0)
    print(f"CACHE_SUMMARY restore_after_side1={r_after['restore_pct']}% wall_s={r_after['wall_s']}s cycles={a.cycles} ok={ok}", flush=True)
    return 0 if ok else 2


if __name__ == "__main__":
    sys.exit(main())
