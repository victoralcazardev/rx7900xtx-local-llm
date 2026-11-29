#!/usr/bin/env python3
"""Which tensors differ between two remote GGUFs of the same layout (Unbound v2.1 vs. v3 Q8_0)?

Reads both headers and, for every tensor, one 64 KiB sample from the middle of its data with HTTP range requests
(2 threads, retried on HTTP 429); a tensor whose sample matches is reported "same (sampled)", not proven identical.
usage: diff_unbound_versions.py <url-a> <url-b>
"""
import collections
import hashlib
import importlib.util
import pathlib
import re
import sys
import time
import urllib.error
from concurrent.futures import ThreadPoolExecutor

spec = importlib.util.spec_from_file_location(
    "graft", pathlib.Path(__file__).resolve().parents[2] / "20261124-nib-trial/raw/graft_unbound_q8.py")
graft = importlib.util.module_from_spec(spec)
spec.loader.exec_module(graft)
K = 64 << 10


def get(src, off, n):
    for wait in (5, 15, 45, 120):
        try:
            return hashlib.sha256(src.read_at(off, n)).digest()
        except urllib.error.HTTPError as e:
            if e.code != 429:
                raise
            time.sleep(wait)
    raise IOError(f"rate-limited at {off}")


def main():
    a, b = graft.Src(sys.argv[1]), graft.Src(sys.argv[2])
    ta, tb = graft.parse(a), graft.parse(b)
    assert ta.keys() == tb.keys(), "different tensor names"
    order = sorted(ta, key=lambda n: ta[n][2])
    spans = {n: (ta[n][2], (ta[order[i + 1]][2] if i + 1 < len(order) else ta[n][2] + 4096) - ta[n][2])
             for i, n in enumerate(order)}

    def sample(n):
        if ta[n][:2] != tb[n][:2]:
            return n, "type/shape differs"
        off_a, size = spans[n]
        off_b = tb[n][2]
        rel, m = max(0, size // 2 - K // 2), min(K, size)
        return n, ("same (sampled)" if get(a, off_a + rel, m) == get(b, off_b + rel, m) else "differs")

    with ThreadPoolExecutor(2) as ex:
        res = dict(ex.map(sample, order))
    groups = collections.Counter()
    for n, v in res.items():
        groups[(re.sub(r"^blk\.\d+\.", "blk.N.", n), v)] += 1
    for (kind, v), c in sorted(groups.items()):
        print(f"{c:4d}  {v:16s} {kind}")


if __name__ == "__main__":
    main()
