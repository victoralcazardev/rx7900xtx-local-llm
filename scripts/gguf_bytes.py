#!/usr/bin/env python3
"""Exact tensor bytes of a GGUF (v2/v3), per ggml type and per byte group, standard library only.

Bytes come from each tensor's element count and its ggml type block size, never from offset
deltas (those include alignment padding). An unknown ggml type or an element count that is not a
multiple of the block size is an error. Groups feed scripts/ceiling.py:
  experts     routed expert tensors (`*_exps*`), read top_k / n_experts per decode token
  token_embd  input embedding (one row read per token)
  output      output head
  dense       everything else (attention, shared experts, norms, MTP/nextn layers)

usage: gguf_bytes.py <file.gguf> [...]           # JSON on stdout, one object per file
       gguf_bytes.py --alias <alias> [...]        # resolve through models.toml + local*.toml
"""
from __future__ import annotations

import argparse
import json
import pathlib
import struct
import sys

# ggml type id -> (name, block_elems, block_bytes); ggml/include/ggml.h + ggml.c type_traits.
# NVFP4 and Q2_0 as in nib src/gguf_loader.cpp (tensor_raw_bytes).
GGML_TYPE_BLOCK = {
    0: ("F32", 1, 4), 1: ("F16", 1, 2), 2: ("Q4_0", 32, 18), 3: ("Q4_1", 32, 20),
    6: ("Q5_0", 32, 22), 7: ("Q5_1", 32, 24), 8: ("Q8_0", 32, 34), 9: ("Q8_1", 32, 36),
    10: ("Q2_K", 256, 84), 11: ("Q3_K", 256, 110), 12: ("Q4_K", 256, 144),
    13: ("Q5_K", 256, 176), 14: ("Q6_K", 256, 210), 15: ("Q8_K", 256, 292),
    16: ("IQ2_XXS", 256, 66), 17: ("IQ2_XS", 256, 74), 18: ("IQ3_XXS", 256, 98),
    19: ("IQ1_S", 256, 50), 20: ("IQ4_NL", 32, 18), 21: ("IQ3_S", 256, 110),
    22: ("IQ2_S", 256, 82), 23: ("IQ4_XS", 256, 136), 24: ("I8", 1, 1), 25: ("I16", 1, 2),
    26: ("I32", 1, 4), 27: ("I64", 1, 8), 28: ("F64", 1, 8), 29: ("IQ1_M", 256, 56),
    30: ("BF16", 1, 2), 34: ("TQ1_0", 256, 54), 35: ("TQ2_0", 256, 66), 39: ("MXFP4", 32, 17),
    40: ("NVFP4", 64, 36), 42: ("Q2_0", 64, 18),
}
# GGUF metadata value types -> struct format (8 = string, 9 = array)
SCALAR = {0: "B", 1: "b", 2: "H", 3: "h", 4: "I", 5: "i", 6: "f", 7: "?", 10: "Q", 11: "q", 12: "d"}
KEPT_SUFFIXES = (".block_count", ".expert_count", ".expert_used_count", ".context_length",
                 ".embedding_length")


class Reader:
    def __init__(self, f):
        self.f = f

    def take(self, fmt: str):
        size = struct.calcsize("<" + fmt)
        data = self.f.read(size)
        if len(data) != size:
            raise ValueError("truncated GGUF header")
        return struct.unpack("<" + fmt, data)[0]

    def string(self) -> str:
        return self.f.read(self.take("Q")).decode("utf-8", "replace")

    def value(self, vtype: int):
        if vtype in SCALAR:
            return self.take(SCALAR[vtype])
        if vtype == 8:
            return self.string()
        if vtype == 9:
            etype, count = self.take("I"), self.take("Q")
            if etype in SCALAR:  # skip fixed-size arrays without decoding them
                self.f.seek(count * struct.calcsize("<" + SCALAR[etype]), 1)
            else:
                for _ in range(count):
                    self.value(etype)
            return None
        raise ValueError(f"unknown GGUF metadata value type {vtype}")


def tensor_bytes(dims: list[int], ggml_type: int) -> int:
    if ggml_type not in GGML_TYPE_BLOCK:
        raise ValueError(f"unknown ggml_type {ggml_type}")
    name, block_elems, block_bytes = GGML_TYPE_BLOCK[ggml_type]
    n = 1
    for d in dims:
        n *= d
    if n % block_elems:
        raise ValueError(f"{n} elements is not a multiple of the {name} block ({block_elems})")
    return n // block_elems * block_bytes


def group_of(name: str) -> str:
    if "_exps" in name:
        return "experts"
    if name.startswith("token_embd"):
        return "token_embd"
    if name.startswith("output.") or name == "output":
        return "output"
    return "dense"


def read_gguf(path: pathlib.Path) -> dict:
    """Parse header, metadata and tensor descriptors; return byte totals."""
    with open(path, "rb") as f:
        r = Reader(f)
        if f.read(4) != b"GGUF":
            raise ValueError(f"{path.name}: not a GGUF file")
        version = r.take("I")
        if version not in (2, 3):
            raise ValueError(f"{path.name}: unsupported GGUF version {version}")
        n_tensors, n_kv = r.take("Q"), r.take("Q")
        meta = {}
        for _ in range(n_kv):
            key = r.string()
            val = r.value(r.take("I"))
            if key == "general.architecture" or key.endswith(KEPT_SUFFIXES):
                meta[key] = val
        by_type, groups, total = {}, {}, 0
        for _ in range(n_tensors):
            name = r.string()
            dims = [r.take("Q") for _ in range(r.take("I"))]
            ggml_type = r.take("I")
            r.take("Q")  # data offset: unused, bytes come from the block size
            nbytes = tensor_bytes(dims, ggml_type)
            tname = GGML_TYPE_BLOCK[ggml_type][0]
            by_type[tname] = by_type.get(tname, 0) + nbytes
            g = group_of(name)
            groups[g] = groups.get(g, 0) + nbytes
            total += nbytes
    return dict(file=path.name, gguf_version=version, file_bytes=path.stat().st_size,
                n_tensors=n_tensors, tensor_bytes=total, unknown_types=0, metadata=meta,
                by_type=dict(sorted(by_type.items())), groups=dict(sorted(groups.items())))


def alias_paths(aliases: list[str]) -> list[tuple[str, pathlib.Path]]:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    import manifest  # noqa: E402  (LOCAL_MANIFEST selects local*.toml)

    m = manifest.load()
    out = []
    for alias in aliases:
        if alias not in m.models:
            raise SystemExit(f"unknown alias {alias}")
        out.append((alias, m.models[alias].gguf))
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("paths", nargs="*", type=pathlib.Path)
    ap.add_argument("--alias", nargs="+", default=[])
    a = ap.parse_args(argv)
    targets = [(None, p) for p in a.paths] + (alias_paths(a.alias) if a.alias else [])
    if not targets:
        ap.error("give GGUF paths or --alias")
    rc = 0
    for alias, path in targets:
        try:
            res = read_gguf(path)
        except (OSError, ValueError) as e:
            print(f"{path.name}: ERROR {e}", file=sys.stderr)
            rc = 1
            continue
        if res["tensor_bytes"] > res["file_bytes"]:
            print(f"{path.name}: ERROR tensor bytes exceed file size", file=sys.stderr)
            rc = 1
        if alias:
            res = dict(alias=alias, **res)
        print(json.dumps(res))
    return rc


if __name__ == "__main__":
    sys.exit(main())
