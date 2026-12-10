#!/usr/bin/env python3
"""Task 4: one growing single-slot chat session, resent whole every turn (prefix cache reuse).

Turn k grows the conversation to start + k*step prompt tokens (start inclusive, end exclusive),
appending a new slice of the repo docs corpus plus a short question. Streams each reply; a read
that waits --stall-s seconds without a new chunk while /health answers 200 is a stall (exit 1).
Logs per turn: prompt tokens, cached tokens, pp, tg, draft_n / draft_n_accepted, VRAM used.

    python3 grow_session.py --port 8080 --start 80000 --end 140000 --step 8000 --stall-s 120

Exit: 0 = every turn returned tokens, 1 = stall, empty reply, or request error. Stdlib only.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import socket
import sys
import time
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[3]
VRAM = pathlib.Path("/sys/class/drm/card1/device/mem_info_vram_used")
QUESTION = "\n\nIn three short bullet points, what does the last section above cover?"


def post(port, path, body, timeout):
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    return urllib.request.urlopen(req, timeout=timeout)


def healthy(port):
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=5) as r:
            return r.status == 200
    except OSError:
        return False


def vram_mib():
    return int(VRAM.read_text()) // 1048576 if VRAM.exists() else None


def stream_turn(port, messages, max_tokens, stall_s, deadline_s):
    body = {"messages": messages, "max_tokens": max_tokens, "stream": True,
            "stream_options": {"include_usage": True},
            "temperature": 1.0, "top_k": 20, "min_p": 0.0,
            "chat_template_kwargs": {"enable_thinking": False}}
    t0 = time.monotonic()
    parts, timings, usage = [], None, None
    resp = post(port, "/v1/chat/completions", body, timeout=stall_s)  # socket read timeout
    with resp:
        while True:
            if time.monotonic() - t0 > deadline_s:
                raise TimeoutError(f"request exceeded {deadline_s}s")
            try:
                raw = resp.readline()
            except (socket.timeout, TimeoutError):
                if healthy(port):
                    raise RuntimeError(f"STALL: no new chunk for {stall_s}s with /health 200")
                raise
            if not raw:
                break
            line = raw.decode("utf-8", "replace").strip()
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            chunk = json.loads(data)
            timings = chunk.get("timings") or timings
            usage = chunk.get("usage") or usage
            for ch in chunk.get("choices") or []:
                parts.append((ch.get("delta") or {}).get("content") or "")
    return "".join(parts), timings or {}, usage or {}, time.monotonic() - t0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--port", default="8080")
    ap.add_argument("--start", type=int, default=80000)
    ap.add_argument("--end", type=int, default=140000)
    ap.add_argument("--step", type=int, default=8000)
    ap.add_argument("--stall-s", type=int, default=120)
    ap.add_argument("--timeout", type=int, default=900, help="per-request deadline, s")
    ap.add_argument("--max-tokens", type=int, default=256)
    ap.add_argument("--out", default=str(pathlib.Path(__file__).with_name("grow_session.jsonl")))
    a = ap.parse_args(argv)

    corpus = "\n\n".join(p.read_text(encoding="utf-8") for p in sorted((ROOT / "docs").rglob("*.md")))
    sample = corpus[:200000]
    with post(a.port, "/tokenize", {"content": sample, "add_special": False}, 120) as r:
        cpt = len(sample) / len(json.load(r)["tokens"])
    pos, messages, total, rc = 0, [], 0, 0
    out = open(a.out, "w", encoding="utf-8")
    targets = list(range(a.start, a.end, a.step))
    for k, target in enumerate(targets, 1):
        need_chars = int((target - total) * cpt)
        if pos + need_chars > len(corpus):
            pos = 0  # shortcut: wraps the corpus, fine while one pass covers the largest turn
        messages.append({"role": "user", "content": corpus[pos:pos + need_chars] + QUESTION})
        pos += need_chars
        try:
            text, t, u, wall = stream_turn(a.port, messages, a.max_tokens, a.stall_s, a.timeout)
        except Exception as e:  # stall, timeout or HTTP error: record and stop
            row = {"turn": k, "target": target, "error": str(e), "health": healthy(a.port)}
            print(json.dumps(row), file=out, flush=True)
            print(f"FAIL turn {k}: {e}", file=sys.stderr)
            return 1
        messages.append({"role": "assistant", "content": text})
        total = (u.get("prompt_tokens") or 0) + (u.get("completion_tokens") or 0)
        row = {"turn": k, "target": target, "prompt_tokens": u.get("prompt_tokens"),
               "cache_n": t.get("cache_n"), "prompt_n": t.get("prompt_n"),
               "pp": round(t.get("prompt_per_second") or 0, 1),
               "gen": t.get("predicted_n"), "tg": round(t.get("predicted_per_second") or 0, 2),
               "draft_n": t.get("draft_n"), "draft_n_accepted": t.get("draft_n_accepted"),
               "vram_mib": vram_mib(), "wall_s": round(wall, 1), "chars": len(text),
               "head": text[:120]}
        print(json.dumps(row), file=out, flush=True)
        print(json.dumps(row))
        if not text.strip():
            print(f"FAIL turn {k}: empty content", file=sys.stderr)
            rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main())
