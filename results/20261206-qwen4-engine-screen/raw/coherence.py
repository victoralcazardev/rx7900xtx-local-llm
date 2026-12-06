#!/usr/bin/env python3
"""T1 coherence: needle probes at several prompt lengths, one body for both arms (S5).

Same request body as the depth sweep: reasoning_effort "none" (as bench/depth_http.py sends),
card sampling (temperature 1.0, top_p 0.95, top_k 20, min_p 0.0) and Avalon's
chat_template_kwargs {"enable_thinking": false} workaround. Reuses bench/needle_http.py's seeded
haystack builder and the same depths/seeds as the two T0d smokes, so the numbers compare directly.

usage: coherence.py --port 8080 --label avalon --out <raw>/avalon.needles.jsonl
"""
from __future__ import annotations

import argparse
import json
import pathlib
import random
import sys
import time
import urllib.request

def _repo_root(start: pathlib.Path) -> pathlib.Path:
    for p in [start, *start.parents]:
        if (p / "bench" / "depth_http.py").exists():
            return p
    raise SystemExit("run this script from inside the repository")


REPO = _repo_root(pathlib.Path(__file__).resolve())
sys.path.insert(0, str(REPO / "bench"))
from needle_http import build  # noqa: E402

T1 = pathlib.Path(__file__).resolve().parent
POOL_PATH = REPO / "_tmp/maya/gsm/gsm8k-test.jsonl"
SEED = 20261124
DEPTHS = (2048, 30720, 122880, 245760)  # same request targets as the T0d smokes


def ask(port: str, body: dict) -> dict:
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        json.dumps(body).encode(),
        {"Content-Type": "application/json"},
    )
    t = time.monotonic()
    with urllib.request.urlopen(req, timeout=7200) as resp:
        r = json.load(resp)
    msg = r["choices"][0].get("message") or {}
    return dict(
        wall_s=round(time.monotonic() - t, 1),
        prompt_tokens=r["usage"]["prompt_tokens"],
        completion_tokens=r["usage"]["completion_tokens"],
        finish_reason=r["choices"][0].get("finish_reason"),
        timings=r.get("timings") or {},
        reasoning_chars=len(msg.get("reasoning_content") or msg.get("reasoning") or ""),
        content=msg.get("content") or "",
    )


def draft(timings: dict) -> dict:
    n, acc = timings.get("draft_n"), timings.get("draft_n_accepted")
    if n is None and acc is None:
        return {}
    return dict(draft_n=n, draft_n_accepted=acc,
                accept=None if not n else round(acc / n, 3))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="8080")
    ap.add_argument("--label", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--sampling", required=True)
    a = ap.parse_args()
    samp = json.loads(a.sampling)
    pool = [json.loads(line)["question"] for line in POOL_PATH.read_text().splitlines()]
    out = pathlib.Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    (T1 / "full").mkdir(parents=True, exist_ok=True)

    with out.open("w", encoding="utf-8") as f:
        for depth in DEPTHS:
            rng = random.Random(SEED * 1000 + depth)
            prompt, facts = build(rng, pool, depth, 4, 3.6)
            body = dict(messages=[{"role": "user", "content": prompt}], max_tokens=300,
                        reasoning_effort="none", **samp)
            rec = ask(a.port, body)
            text = rec.pop("content")
            hits = [{"name": n, "code": c, "percent": p, "hit": c in text} for n, c, p in facts]
            row = dict(label=a.label, depth=depth, needles_found=sum(h["hit"] for h in hits),
                       needles_of=len(hits), needles=hits, **rec, **draft(rec["timings"]))
            row["timings"] = {k: v for k, v in rec["timings"].items()
                              if k in ("prompt_per_second", "predicted_per_second",
                                       "draft_n", "draft_n_accepted")}
            f.write(json.dumps(row) + "\n")
            f.flush()
            (T1 / "full" / f"{a.label}-needle-{depth}.txt").write_text(text, encoding="utf-8")
            print(json.dumps({k: row[k] for k in ("label", "depth", "prompt_tokens", "needles_found",
                                                  "needles_of", "finish_reason", "reasoning_chars",
                                                  "draft_n", "draft_n_accepted")}), flush=True)
            print("----8<---- answer:", flush=True)
            print(text[:500], flush=True)
            print("----8<----", flush=True)


if __name__ == "__main__":
    main()
