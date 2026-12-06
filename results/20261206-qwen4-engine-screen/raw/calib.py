#!/usr/bin/env python3
"""T1 depth calibration: choose --depths and --chars-per-token so bench/depth_http.py measures
the target prompt_tokens (STATUS depths).

depth_http.py turns a depth into a character count: need = int(depth * chars_per_token), then
sends that many characters of the docs corpus. The corpus's chars/token ratio is not constant
(3.12 chars/token in the first 22K chars vs 2.75 in the first 747K), so one chars-per-token
cannot hit four token targets: instead this inverts tokens(chars) per target -- it tokenizes the
exact prompt depth_http.py would send, corrects the character count until prompt_tokens lands
within 0.2%, then reports depths = chars / chars_per_token for the chosen chars_per_token.

usage: calib.py --port 8080 --targets 7800 33000 138000 259000 --cpt 3.4 --out <raw>/calibration.json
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
from depth_http import corpus  # noqa: E402

TAIL = ("\n\nContinue the documentation above with a new section of at least 2,000 words about "
        "tuning long-context inference.")


def prompt_for(base: str, chars: int, nonce: int) -> str:
    filler = (base * (chars // len(base) + 1))[:chars]
    return f"Session {nonce}.\n\n{filler}{TAIL}"


def tokenize(port: str, content: str) -> int:
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/tokenize",
        json.dumps({"content": content}).encode(),
        {"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=1800) as resp:
        return len(json.load(resp)["tokens"])


def invert(port: str, base: str, nonce: int, target: int, start_cpt: float,
           tol: float = 0.002) -> tuple[int, int, int]:
    """Return (chars, prompt_tokens, tokenize_calls) with tokens(chars) closest to target."""
    chars = int(target * start_cpt)
    calls, tok, hist = 0, 0, []
    for _ in range(8):
        tok = tokenize(port, prompt_for(base, chars, nonce))
        calls += 1
        hist.append((chars, tok))
        if abs(tok - target) / target <= tol:
            break
        if len(hist) >= 2:  # secant on the last two points
            (c0, t0), (c1, t1) = hist[-2], hist[-1]
            slope = (t1 - t0) / (c1 - c0) if c1 != c0 else 0
            if slope > 0:
                chars = int(c1 + (target - t1) / slope)
            else:
                chars = int(chars * target / tok)
        else:
            chars = int(chars * target / tok)
    return chars, tok, calls


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="8080")
    ap.add_argument("--targets", type=int, nargs="+", required=True)
    ap.add_argument("--cpt", type=float, default=3.4)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    base = corpus()
    nonce = time.time_ns()
    rows = []
    for target in sorted(a.targets):
        chars, tok, calls = invert(a.port, base, nonce, target, a.cpt)
        depth = max(1, round(chars / a.cpt))
        # What depth_http.py will actually build from this (depth, cpt) pair.
        real_chars = int(depth * a.cpt)
        real_tok = tokenize(a.port, prompt_for(base, real_chars, nonce))
        rows.append(dict(target=target, depth=depth, chars=real_chars, prompt_tokens=real_tok,
                         error_pct=round(100 * (real_tok - target) / target, 2),
                         chars_per_token_actual=round(real_chars / real_tok, 3),
                         tokenize_calls=calls))
    out = dict(corpus_chars=len(base), chars_per_token=a.cpt,
               depths=[r["depth"] for r in rows], per_target=rows,
               worst_error_pct=max(abs(r["error_pct"]) for r in rows), port=a.port)
    pathlib.Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    pathlib.Path(a.out).write_text(json.dumps(out, indent=1), encoding="utf-8")
    print(json.dumps({k: out[k] for k in ("corpus_chars", "chars_per_token", "depths",
                                          "worst_error_pct")}), flush=True)
    for r in rows:
        print("  target %6d -> depth %6d (%7d chars) prompt_tokens %6d (%+.2f%%) ratio %.3f"
              % (r["target"], r["depth"], r["chars"], r["prompt_tokens"], r["error_pct"],
                 r["chars_per_token_actual"]), flush=True)


if __name__ == "__main__":
    main()
