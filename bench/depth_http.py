#!/usr/bin/env python3
"""Decode/prefill speed at context depths over an OpenAI-compatible chat endpoint (server timings).

Engine-agnostic: works against nib, maya, llama-server, Strata, or any server exposing
/v1/chat/completions. Each request is uncached (unique nonce prefix + repo docs repeated to
about --depth tokens). Reports median prompt_per_second and predicted_per_second.

usage: depth_http.py <port> --depths 512 8192 32768 131072 250000 [--gen 256] [--repeats 3]
       [--sampling '{"temperature":1.0,"top_k":256}'] [--chars-per-token 3.4] [--out FILE] [--label L]
"""
from __future__ import annotations

import argparse
import contextlib
import json
import pathlib
import statistics
import time
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]


def corpus(docs_dir: pathlib.Path | None = None) -> str:
    base = docs_dir or (ROOT / "docs")
    return "\n\n".join(p.read_text(encoding="utf-8") for p in sorted(base.rglob("*.md")))


def summarize_rows(label: str, depth: int, rows: list[dict]) -> dict:
    pps = [x["pp"] for x in rows if x.get("pp") is not None]
    tgs = [x["tg"] for x in rows if x.get("tg") is not None]
    return dict(
        label=label,
        depth=depth,
        prompt_tokens=rows[0]["prompt_tokens"],
        pp=round(statistics.median(pps), 1) if pps else None,
        tg=round(statistics.median(tgs), 2) if tgs else None,
        gen=[x["gen"] for x in rows],
        tg_all=[None if x.get("tg") is None else round(x["tg"], 2) for x in rows],
        mtp=[x.get("mtp_tok_per_round") for x in rows],
        accept=[
            None if x.get("mtp_avg_accepted") is None else round(x["mtp_avg_accepted"], 3)
            for x in rows
        ],
    )


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("port")
    ap.add_argument("--depths", type=int, nargs="+", required=True)
    ap.add_argument("--gen", type=int, default=256)
    ap.add_argument("--repeats", type=int, default=3)
    ap.add_argument("--sampling", default='{"temperature":1.0,"top_k":256}')
    ap.add_argument("--chars-per-token", type=float, default=3.4)
    ap.add_argument("--label", default="")
    ap.add_argument("--out")
    a = ap.parse_args()
    base = corpus()
    samp = json.loads(a.sampling)
    with (open(a.out, "a", encoding="utf-8") if a.out else contextlib.nullcontext()) as out:
        for depth in a.depths:
            rows = []
            for _ in range(a.repeats):
                need = int(depth * a.chars_per_token)
                filler = (base * (need // len(base) + 1))[:need]
                prompt = (
                    f"Session {time.time_ns()}.\n\n{filler}\n\nContinue the documentation above with a new "
                    "section of at least 2,000 words about tuning long-context inference."
                )
                body = dict(
                    messages=[{"role": "user", "content": prompt}],
                    max_tokens=a.gen,
                    reasoning_effort="none",
                    **samp,
                )
                req = urllib.request.Request(
                    f"http://127.0.0.1:{a.port}/v1/chat/completions",
                    json.dumps(body).encode(),
                    {"Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req, timeout=3600) as resp:
                    r = json.load(resp)
                t = r.get("timings", {})
                rows.append(
                    dict(
                        prompt_tokens=r["usage"]["prompt_tokens"],
                        gen=r["usage"]["completion_tokens"],
                        pp=t.get("prompt_per_second"),
                        tg=t.get("predicted_per_second"),
                        mtp_tok_per_round=t.get("mtp_tok_per_round"),
                        mtp_avg_accepted=t.get("mtp_avg_accepted"),
                    )
                )
            res = summarize_rows(a.label, depth, rows)
            print(json.dumps(res), flush=True)
            if out:
                out.write(json.dumps(res) + "\n")
                out.flush()


if __name__ == "__main__":
    main()
