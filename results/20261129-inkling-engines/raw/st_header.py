#!/usr/bin/env python3
"""Summarize the expert tensor dtypes of a remote safetensors file by layer band, reading only its header.

usage: st_header.py <url>
"""
import collections
import json
import struct
import sys
import urllib.request


def rng(url, a, b):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"Range": f"bytes={a}-{b}"})).read()


url = sys.argv[1]
n = struct.unpack("<Q", rng(url, 0, 7))[0]
hdr = json.loads(rng(url, 8, 8 + n - 1))
hdr.pop("__metadata__", None)
bands = collections.Counter()
for name, t in hdr.items():
    if ".experts." in name and "layers." in name:
        layer = int(name.split("layers.")[1].split(".")[0])
        bands[("L0-19" if layer < 20 else "L20-23", name.split("experts.")[1], t["dtype"])] += 1
for key, count in sorted(bands.items()):
    print(count, *key)
for name in sorted(hdr):
    if name.endswith(("layers.19.mlp.experts.w13_weight", "layers.20.mlp.experts.w13_weight")):
        print(name, hdr[name]["dtype"], hdr[name]["shape"])
print("tensors", len(hdr), "header bytes", n)
