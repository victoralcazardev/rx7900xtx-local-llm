#!/usr/bin/env python3
"""T1 text skim: one request per depth with the exact depth_http.py prompt and body, keeping the
generated text so every sweep length can be eyeballed for garbage (S5). depth_http.py's jsonl does
not keep text, so this reproduces its request and records an excerpt plus the full timing block
(depth_http.py only extracts the mtp_* acceptance keys, which neither build emits).

usage: textcheck.py --port 8080 --depths 138000 259000 --chars-per-token 3.55 --sampling '<json>' \
         --label avalon --out <raw>/avalon.text.jsonl --full-dir _tmp/qwen4/t1/full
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
    raise SystemExit("run this script from inside the repository")


REPO = _repo_root(pathlib.Path(__file__).resolve())
sys.path.insert(0, str(REPO / "bench"))
from depth_http import corpus, is_looping  # noqa: E402

TAIL = ("\n\nContinue the documentation above with a new section of at least 2,000 words about "
        "tuning long-context inference.")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="8080")
    ap.add_argument("--depths", type=int, nargs="+", required=True)
    ap.add_argument("--gen", type=int, default=256)
    ap.add_argument("--chars-per-token", type=float, required=True)
    ap.add_argument("--sampling", required=True)
    ap.add_argument("--label", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--full-dir", required=True)
    a = ap.parse_args()
    base = corpus()
    samp = json.loads(a.sampling)
    out = pathlib.Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    full = pathlib.Path(a.full_dir)
    full.mkdir(parents=True, exist_ok=True)

    with out.open("w", encoding="utf-8") as f:
        for depth in a.depths:
            need = int(depth * a.chars_per_token)
            filler = (base * (need // len(base) + 1))[:need]
            prompt = f"Session {time.time_ns()}.\n\n{filler}{TAIL}"
            body = dict(messages=[{"role": "user", "content": prompt}], max_tokens=a.gen,
                        reasoning_effort="none", **samp)
            req = urllib.request.Request(
                f"http://127.0.0.1:{a.port}/v1/chat/completions",
                json.dumps(body).encode(),
                {"Content-Type": "application/json"},
            )
            t = time.monotonic()
            with urllib.request.urlopen(req, timeout=7200) as resp:
                r = json.load(resp)
            msg = r["choices"][0].get("message") or {}
            text = msg.get("content") or ""
            tim = r.get("timings") or {}
            n, acc = tim.get("draft_n"), tim.get("draft_n_accepted")
            row = dict(label=a.label, depth=depth, prompt_tokens=r["usage"]["prompt_tokens"],
                       completion_tokens=r["usage"]["completion_tokens"],
                       finish_reason=r["choices"][0].get("finish_reason"),
                       wall_s=round(time.monotonic() - t, 1),
                       pp=tim.get("prompt_per_second"), tg=tim.get("predicted_per_second"),
                       draft_n=n, draft_n_accepted=acc,
                       accept=None if not n else round(acc / n, 3),
                       loop=is_looping(text),
                       reasoning_chars=len(msg.get("reasoning_content") or msg.get("reasoning") or ""),
                       chars=len(text), head=text[:400], tail=text[-400:])
            f.write(json.dumps(row) + "\n")
            f.flush()
            (full / f"{a.label}-depth-{depth}.txt").write_text(text, encoding="utf-8")
            print(json.dumps({k: row[k] for k in ("label", "depth", "prompt_tokens", "completion_tokens",
                                                  "finish_reason", "pp", "tg", "draft_n",
                                                  "draft_n_accepted", "accept", "loop")}), flush=True)


if __name__ == "__main__":
    main()
