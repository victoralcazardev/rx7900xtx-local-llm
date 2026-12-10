#!/usr/bin/env python3
"""Task 8: share of corpus tokens a draft-vocab list keeps (counts ids, not unique ids).

    python3 vocab_coverage.py --port 8080 --lists latin.bin en-fr.bin --text es.txt code-dir docs-dir

Each --text is a file or a directory (its text files by EXTS, concatenated).
Tokenizes with the server's /tokenize (add_special false), counts how many ids fall in each list
(little-endian int32 ids), writes coverage.json, and picks the list with the higher minimum
coverage across corpora (ties -> smaller list). Exit 0 = best min coverage >= 90%, 1 = below
(stop B7), 2 = input error (empty corpus or list). Stdlib only.
"""
from __future__ import annotations

import argparse
import array
import json
import pathlib
import sys
import urllib.request

EXTS = {".md", ".py", ".txt", ".pyi", ".toml", ".patch", ".diff", ".json", ".sh"}


def read_ids(path):
    a = array.array("i")
    a.frombytes(pathlib.Path(path).read_bytes())
    if sys.byteorder != "little":
        a.byteswap()
    return set(a)


def read_corpus(path):
    p = pathlib.Path(path)
    files = [p] if p.is_file() else sorted(f for f in p.rglob("*") if f.is_file() and f.suffix in EXTS)
    return "\n\n".join(f.read_text(encoding="utf-8", errors="ignore") for f in files)


def tokenize(port, text, chunk=200_000):
    ids = []
    for i in range(0, len(text), chunk):  # shortcut: chunk edges split a few BPE pieces, negligible
        body = json.dumps({"content": text[i:i + chunk], "add_special": False}).encode()
        req = urllib.request.Request(f"http://127.0.0.1:{port}/tokenize", body,
                                     {"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=300) as r:
            ids += json.load(r)["tokens"]
    return ids


def coverage(ids, vocab):
    return sum(1 for t in ids if t in vocab) / len(ids) * 100


def choose(table, sizes):
    """table: {list: {corpus: pct}} -> (best list, its min pct). Ties -> smaller list."""
    best = max(table, key=lambda l: (min(table[l].values()), -sizes[l]))
    return best, min(table[best].values())


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--port", default="8080")
    ap.add_argument("--lists", nargs="+", required=True)
    ap.add_argument("--text", nargs="+", required=True)
    ap.add_argument("--out", default=str(pathlib.Path(__file__).parent / "b7" / "coverage.json"))
    ap.add_argument("--min", type=float, default=90.0)
    a = ap.parse_args(argv)

    vocabs = {pathlib.Path(l).name: read_ids(l) for l in a.lists}
    for name, v in vocabs.items():
        if not v:
            print(f"ERROR: empty list {name}", file=sys.stderr)
            return 2
    corpora = {}
    for t in a.text:
        text = read_corpus(t)
        if not text.strip():
            print(f"ERROR: empty corpus {t}", file=sys.stderr)
            return 2
        corpora[pathlib.Path(t).name] = tokenize(a.port, text)
    table = {l: {c: round(coverage(ids, v), 3) for c, ids in corpora.items()} for l, v in vocabs.items()}
    sizes = {l: len(v) for l, v in vocabs.items()}
    best, best_min = choose(table, sizes)
    res = {"coverage_pct": table, "list_ids": sizes,
           "corpus_tokens": {c: len(ids) for c, ids in corpora.items()},
           "chosen": best, "chosen_min_pct": best_min, "threshold_pct": a.min,
           "b7_continue": best_min >= a.min}
    pathlib.Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    pathlib.Path(a.out).write_text(json.dumps(res, indent=2) + "\n")
    print(json.dumps(res, indent=2))
    return 0 if best_min >= a.min else 1


if __name__ == "__main__":
    # self-check of the selection rule: higher min wins, ties go to the smaller list
    assert choose({"a": {"x": 95, "y": 91}, "b": {"x": 99, "y": 90}}, {"a": 9, "b": 1})[0] == "a"
    assert choose({"a": {"x": 95}, "b": {"x": 95}}, {"a": 9, "b": 1})[0] == "b"
    sys.exit(main())
