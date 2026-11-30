#!/usr/bin/env python3
"""Graft Inkling-2-Mini-Prime v1.1's changed tensors onto the Nib-Pack NVFP4-Mixed GGUF.

Nib-Pack keeps the layers 0-19 expert weights in the native NVFP4 layout (GGUF type 40) with F32
`.scale` companions, and everything else Q8_0 -- the three types the nib loader reads. nokeepai's
Prime v1.1 (refusal-preserving, anti-over-thinking add-on) rewrites the attention projections, the
`attn_rel` tables and the expert tensors of the base model. This script proves that claim tensor by
tensor and, only if the gate holds, copies Prime's bytes over a copy of the pack at the same
offsets. Prime also recomputed the 40 per-expert F32 `.scale` companions (same quantity, ratios
0.996-1.004 against the pack), and nib multiplies the NVFP4 payload by that per-expert scale, so
payload and scale travel together; the pack's own `.scale` values stay only where the payload did.

Gate (all must hold before anything is written):
  a. every shared tensor has the same type and shape, except the documented layout difference:
     Nib-Pack stores the small `attn_sink_proj` / `attn_{k,v}_conv_proj` projections Q8_0 (the nib
     loader has no BF16 path) where the Unsloth layout Prime copies keeps them BF16. Each such
     tensor is printed with that explanation.
  b. the tensors that differ in bytes are exactly Prime's modified set: 120 attention projections
     (q/k/v/output/gate), 24 `attn_rel`, 48 experts (`ffn_gate_up_exps`, `ffn_down_exps`) and the
     40 expert `.scale` companions, 232 in total.
  c. every other shared tensor with the same type and shape is byte-identical, so Prime's NVFP4
     expert bytes use the pack's block layout. (Every NVFP4 tensor is modified, so this identity
     check cannot by itself prove the NVFP4 block layout; the loader source and the block
     structure of both files do.)
  d. the `.scale` companions exist in both files and are either identical or grafted together
     with their expert payload, so no payload is left under the other model's outer scale.
  e. the GGUF metadata differs only in the model-name keys and `general.sampling.top_k`; the
     output keeps the pack's header unchanged, so B's values are never copied (documented).

usage: graft_prime_nib.py <nib-pack.gguf> <prime.gguf> <out.gguf> [--dry-run]
"""
import argparse
import hashlib
import math
import os
import re
import shutil
import struct
import sys

CHUNK = 8 << 20
BUF = 8 << 20
HOME = os.path.expanduser("~")


def pretty(path):
    """Show a path under the home directory as `~/...` so logs carry no personal absolute path."""
    return "~" + path[len(HOME):] if HOME and path.startswith(HOME + os.sep) else path


# GGUF metadata value types used here: code -> (byte size, struct format).
SCALAR = {0: (1, "<B"), 1: (1, "<b"), 2: (2, "<H"), 3: (2, "<h"), 4: (4, "<I"),
          5: (4, "<i"), 6: (4, "<f"), 7: (1, "<?"), 10: (8, "<Q"), 11: (8, "<q"), 12: (8, "<d")}
# ggml tensor types both files use: code -> (elements per block, bytes per block). A type outside
# this table stops the run; the per-tensor span check below would catch a wrong entry.
TYPE_SIZE = {0: (1, 4),     # F32
             1: (1, 2),     # F16
             8: (32, 34),   # Q8_0
             30: (1, 2),    # BF16
             40: (32, 18)}  # NVFP4: 16 B packed 4-bit + 2 e4m3 sub-block scales per 32
TYPE_NAME = {0: "F32", 1: "F16", 8: "Q8_0", 30: "BF16", 40: "NVFP4"}
# The per-expert outer scale of the NVFP4 experts (one F32 per expert).
SCALE_RE = re.compile(r"^blk\.\d+\.ffn_(gate_up|down)_exps\.scale$")
# Prime's modified set: (label, regex, expected count).
GROUPS = (
    ("attention projections", re.compile(r"^blk\.\d+\.attn_(q|k|v|output|gate)\.weight$"), 120),
    ("attn_rel", re.compile(r"^blk\.\d+\.attn_rel\.weight$"), 24),
    ("experts", re.compile(r"^blk\.\d+\.ffn_(gate_up|down)_exps\.weight$"), 48),
    ("expert scales", SCALE_RE, 40),
)
# The documented type difference: small sink/conv projections, Q8_0 in the pack, BF16 in Prime.
LAYOUT_MISMATCH = re.compile(r"^blk\.\d+\.(attn_sink_proj|attn_[kv]_conv_proj)\.weight$")
# Metadata keys allowed to differ. The output keeps A's header, so these values stay A's; top_k is
# listed because Prime's release carries 0 where the pack carries 50.
NAME_KEYS = {"general.name", "general.basename"}
ACCEPTED_META = NAME_KEYS | {"general.sampling.top_k"}


class Reader:
    """Buffered sequential reader; `read_at` may seek the handle without invalidating the buffer."""

    def __init__(self, path):
        self.path = path
        self.f = open(path, "rb")
        self.size = os.fstat(self.f.fileno()).st_size
        self.pos, self.buf, self.buf_at = 0, b"", 0

    def close(self):
        self.f.close()

    def read_at(self, off, n):
        self.f.seek(off)
        return self.f.read(n)

    def read(self, n):
        end = self.pos + n
        if not (self.buf_at <= self.pos and end <= self.buf_at + len(self.buf)):
            self.buf_at = self.pos
            self.buf = self.read_at(self.pos, max(n, BUF))
        out = self.buf[self.pos - self.buf_at:end - self.buf_at]
        if len(out) != n:
            raise IOError(f"{self.path}: short read at {self.pos} ({n} bytes)")
        self.pos = end
        return out


def sha256_range(f, off, n):
    h = hashlib.sha256()
    f.seek(off)
    left = n
    while left:
        b = f.read(min(CHUNK, left))
        if not b:
            raise IOError(f"short read at {off + n - left}")
        h.update(b)
        left -= len(b)
    return h.hexdigest()


def parse(path):
    """Read a GGUF header: metadata (key -> digest/preview), tensors, data start and file size."""
    r = Reader(path)

    def u32():
        return struct.unpack("<I", r.read(4))[0]

    def u64():
        return struct.unpack("<Q", r.read(8))[0]

    def string():
        return r.read(u64()).decode("utf-8", "replace")

    def read_value(t):
        """Decode a metadata value, returning (digest, preview, scalar value or None)."""
        start = r.pos
        value = None
        if t in SCALAR:
            n, fmt = SCALAR[t]
            value = struct.unpack(fmt, r.read(n))[0]
            preview = repr(value)
        elif t == 8:
            s = string()
            preview = repr(s if len(s) <= 80 else s[:77] + "...")
        elif t == 9:
            et, n = u32(), u64()
            if et == 8:
                for _ in range(n):
                    string()
            elif et in SCALAR:
                r.read(SCALAR[et][0] * n)
            else:
                raise ValueError(f"{path}: unknown GGUF array element type {et}")
            preview = f"array[type {et} x {n}]"
        else:
            raise ValueError(f"{path}: unknown GGUF metadata type {t}")
        return sha256_range(r.f, start, r.pos - start), preview, value

    if r.read(4) != b"GGUF":
        raise ValueError(f"{path}: not a GGUF file")
    version = u32()
    if version != 3:
        raise ValueError(f"{path}: GGUF version {version}, expected 3")
    n_tensors, n_kv = u64(), u64()
    align = 32
    kv = {}
    for _ in range(n_kv):
        key = string()
        t = u32()
        digest, preview, value = read_value(t)
        if key == "general.alignment":
            align = value
        kv[key] = (t, digest, preview)
    raw = []
    for _ in range(n_tensors):
        name = string()
        dims = tuple(u64() for _ in range(u32()))
        ttype, off = u32(), u64()
        if ttype not in TYPE_SIZE:
            raise ValueError(f"{path}: {name}: unsupported GGUF type {ttype}")
        block, tsize = TYPE_SIZE[ttype]
        nelem = math.prod(dims)
        if nelem % block:
            raise ValueError(f"{path}: {name}: {nelem} elements is not a multiple of {block}")
        raw.append((name, ttype, dims, off, nelem // block * tsize))
    data_start = (r.pos + align - 1) // align * align
    r.close()
    tensors = {}
    for name, ttype, dims, off, nbytes in raw:
        tensors[name] = (ttype, dims, data_start + off, nbytes)
    # Every tensor must occupy its whole span up to the next one, modulo alignment padding.
    spans = sorted((v[2], n) for n, v in tensors.items())
    for i, (off, name) in enumerate(spans):
        nxt = spans[i + 1][0] if i + 1 < len(spans) else r.size
        gap = nxt - off - tensors[name][3]
        if not 0 <= gap < align:
            raise ValueError(f"{path}: {name}: byte size {tensors[name][3]:,} does not fit its "
                             f"span ({nxt - off:,}, gap {gap:,}, alignment {align})")
    return {"path": path, "size": r.size, "align": align, "data_start": data_start,
            "kv": kv, "tensors": tensors}


def hash_tensors(g):
    """sha256 of every tensor, in offset order so each file is read front to back."""
    out = {}
    with open(g["path"], "rb") as f:
        for i, name in enumerate(sorted(g["tensors"], key=lambda n: g["tensors"][n][2])):
            _, _, off, nbytes = g["tensors"][name]
            out[name] = sha256_range(f, off, nbytes)
            if i % 50 == 0:
                print(f"  hashed {i}/{len(g['tensors'])} …", file=sys.stderr)
    return out


def typename(t):
    return TYPE_NAME.get(t, f"type {t}")


def classify(a, b):
    shared = sorted(set(a["tensors"]) & set(b["tensors"]))
    classes = {}
    for n in shared:
        ta, da, _, _ = a["tensors"][n]
        tb, db, _, _ = b["tensors"][n]
        if (ta, da) != (tb, db):
            classes[n] = "mismatch"
        elif a["hashes"][n] == b["hashes"][n]:
            classes[n] = "same"
        else:
            classes[n] = "differ"
    for n in a["tensors"]:
        classes.setdefault(n, "only-A")
    for n in b["tensors"]:
        classes.setdefault(n, "only-B")
    return classes


def scale_ratio_stats(a, b, names):
    """Per-expert B/A ratio of every differing F32 `.scale` tensor: (min, median, max, count)."""
    ratios = []
    with open(a["path"], "rb") as fa, open(b["path"], "rb") as fb:
        for n in names:
            ta, tb = a["tensors"][n], b["tensors"][n]
            if ta[0] != 0 or tb[0] != 0 or ta[1] != tb[1]:
                continue
            fa.seek(ta[2])
            fb.seek(tb[2])
            va = struct.unpack(f"<{ta[3] // 4}f", fa.read(ta[3]))
            vb = struct.unpack(f"<{tb[3] // 4}f", fb.read(tb[3]))
            ratios += [y / x for x, y in zip(va, vb) if x]
    if not ratios:
        return 0.0, 0.0, 0.0, 0
    ratios.sort()
    return ratios[0], ratios[len(ratios) // 2], ratios[-1], len(ratios)


def print_listing(a, b, classes):
    print("\ntensor classification (every name in A ∪ B)")
    print(f"  {'class':<9}{'name':<44}{'type':<7}{'shape':<20}{'bytes':>15}{'offset':>16}")
    for n in sorted(classes):
        tag = classes[n]
        g = b if tag == "only-B" and n not in a["tensors"] else a
        t, dims, off, nbytes = g["tensors"][n]
        tdesc = typename(t)
        if tag == "mismatch":
            tdesc = f"{typename(a['tensors'][n][0])}/{typename(b['tensors'][n][0])}"
        shape = "(" + ", ".join(str(d) for d in dims) + ")"
        print(f"  {tag:<9}{n:<44}{tdesc:<7}{shape:<20}{nbytes:>15,}{off:>16,}")


def check_gate(a, b, classes):
    """Return (rows, problems): rows are (id, result, detail) gate lines."""
    shared = [n for n in classes if classes[n] in ("same", "differ", "mismatch")]
    same = [n for n in shared if classes[n] == "same"]
    differ = sorted(n for n in shared if classes[n] == "differ")
    mismatch = sorted(n for n in shared if classes[n] == "mismatch")
    only_a = sorted(n for n in classes if classes[n] == "only-A")
    only_b = sorted(n for n in classes if classes[n] == "only-B")
    problems, rows = [], []

    # (a) type/shape agreement; only the documented Q8_0/BF16 layout difference may stand.
    bad = [n for n in mismatch
           if not LAYOUT_MISMATCH.match(n)
           or (a["tensors"][n][0], b["tensors"][n][0]) != (8, 30)
           or a["tensors"][n][1] != b["tensors"][n][1]]
    rows.append(("a", "pass" if not bad else "FAIL",
                 f"{len(same) + len(differ)} shared tensors agree on type and shape; "
                 f"{len(mismatch)} documented Q8_0/BF16 layout differences, "
                 f"{len(bad)} unexplained"))
    problems += [f"(a) unexplained type/shape mismatch: {n}" for n in bad]
    for n in mismatch:
        print(f"  layout difference, not grafted: {n}: "
              f"{typename(a['tensors'][n][0])} in A vs {typename(b['tensors'][n][0])} in B, "
              f"same shape {a['tensors'][n][1]} (nib reads no BF16)")

    # (b) the differing set is exactly Prime's modified set.
    grouped, unexpected = set(), []
    counts = []
    for label, rx, want in GROUPS:
        got = sorted(n for n in differ if rx.match(n))
        grouped.update(got)
        counts.append(f"{len(got)} {label}")
        if len(got) != want:
            problems.append(f"(b) {label}: {len(got)} tensors differ, expected {want}")
    unexpected = [n for n in differ if n not in grouped]
    want_total = sum(w for _, _, w in GROUPS)
    rows.append(("b", "pass" if len(differ) == want_total and not unexpected else "FAIL",
                 f"{len(differ)} tensors differ (expected {want_total}); " + ", ".join(counts)))
    problems += [f"(b) unexpected differing tensor: {n}" for n in unexpected]

    # (c) every shared tensor outside the differing set is byte-identical: that is exactly what
    # `same` counts, and (a)+(b) leave no other class for a shared tensor.
    others = [n for n in shared if classes[n] == "same"]
    rows.append(("c", "pass" if len(others) == len(shared) - len(differ) - len(mismatch) else "FAIL",
                 f"{len(others)} other tensors byte-identical; "
                 f"{len(mismatch)} are Q8_0/BF16, not comparable"))

    # (d) the F32 expert `.scale` companions exist in both files and are identical or grafted.
    scale = sorted(n for n in classes if n.endswith(".scale"))
    scale_a = [n for n in scale if n in a["tensors"]]
    scale_b = [n for n in scale if n in b["tensors"]]
    scale_bad = [n for n in scale if classes[n] not in ("same", "differ")]
    scale_diff = [n for n in scale if classes[n] == "differ"]
    lo, med, hi, k = scale_ratio_stats(a, b, scale_diff)
    detail = (f"{len(scale_a)} `.scale` in A, {len(scale_b)} in B, "
              f"{len(scale_a) - len(scale_diff) - len(scale_bad)} identical, "
              f"{len(scale_diff)} grafted with their payload")
    if scale_diff:
        detail += (f" (same quantity: B/A over {k} per-expert values "
                   f"{lo:.6f}-{hi:.6f}, median {med:.6f})")
    rows.append(("d", "pass" if scale_a and scale_a == scale_b and not scale_bad else "FAIL", detail))
    for n in scale_bad:
        problems.append(f"(d) scale companion not usable: {n} ({classes[n]})")

    # (e) metadata differs only in the accepted keys; the output keeps A's header either way.
    kv_a, kv_b = a["kv"], b["kv"]
    meta_diff = [k for k in sorted(set(kv_a) | set(kv_b))
                 if k not in kv_a or k not in kv_b or kv_a[k][1] != kv_b[k][1]]
    meta_bad = [k for k in meta_diff if k not in ACCEPTED_META]
    rows.append(("e", "pass" if not meta_bad else "FAIL",
                 f"{len(kv_a)} metadata keys in A, {len(kv_b)} in B, "
                 f"{len(meta_diff)} differ ({', '.join(meta_diff) or 'none'}), "
                 f"{len(meta_bad)} outside the accepted keys; the output keeps A's header"))
    problems += [f"(e) metadata key differs: {k}" for k in meta_bad]

    if only_a:
        problems.append(f"(c) tensor only in A: {only_a}")
    if only_b:
        problems.append(f"(c) tensor only in B: {only_b}")
    return rows, problems, differ, mismatch, meta_diff


def print_metadata_diff(a, b, meta_diff):
    print("\nmetadata comparison")
    for k in sorted(set(a["kv"]) | set(b["kv"])):
        if k not in a["kv"]:
            print(f"  only in B: {k} = {b['kv'][k][2]}")
        elif k not in b["kv"]:
            print(f"  only in A: {k} = {a['kv'][k][2]}")
        elif a["kv"][k][1] != b["kv"][k][1]:
            print(f"  differs:   {k}: A {a['kv'][k][2]} | B {b['kv'][k][2]}")
    if not meta_diff:
        print("  all keys identical")


def write_graft(a, b, out, differ):
    if os.path.exists(out):
        sys.exit(f"{out} exists; not overwriting")
    tmp = out + ".part"
    print(f"\ncopying {pretty(a['path'])} -> {pretty(tmp)} ({a['size']:,} B)")
    shutil.copyfile(a["path"], tmp)
    grafted = 0
    with open(tmp, "r+b") as f, open(b["path"], "rb") as src:
        for n in differ:
            off = a["tensors"][n][2]
            nbytes = a["tensors"][n][3]
            src.seek(b["tensors"][n][2])
            f.seek(off)
            left = nbytes
            while left:
                chunk = src.read(min(CHUNK, left))
                if not chunk:
                    raise IOError(f"{pretty(b['path'])}: short read in {n}")
                f.write(chunk)
                left -= len(chunk)
            grafted += nbytes
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, out)
    print(f"wrote {pretty(out)}; {len(differ)} tensors, {grafted:,} B replaced")
    return grafted


def verify(a, b, out, classes):
    problems = []
    with open(out, "rb") as f, open(a["path"], "rb") as fa:
        size = os.fstat(f.fileno()).st_size
        if size != a["size"]:
            problems.append(f"size {size:,} != A's {a['size']:,}")
        if sha256_range(f, 0, a["data_start"]) != sha256_range(fa, 0, a["data_start"]):
            problems.append("header bytes changed")
        checked = {"A": 0, "B": 0}
        for n in sorted(a["tensors"], key=lambda x: a["tensors"][x][2]):
            t, dims, off, nbytes = a["tensors"][n]
            if classes[n] == "differ":
                want, which = b["hashes"][n], "B"
            else:
                want, which = a["hashes"][n], "A"
            got = sha256_range(f, off, nbytes)
            checked[which] += 1
            if got != want:
                problems.append(f"{n}: out differs from {which}")
        print(f"verify: {checked['B']} grafted tensors equal B, "
              f"{checked['A']} other tensors equal A")
    return problems, size


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("a", metavar="nib-pack.gguf")
    ap.add_argument("b", metavar="prime.gguf")
    ap.add_argument("out", metavar="out.gguf")
    ap.add_argument("--dry-run", action="store_true",
                    help="classify, hash and gate only; write nothing")
    args = ap.parse_args()

    a, b = parse(args.a), parse(args.b)
    for label, g in (("A", a), ("B", b)):
        counts = {}
        for t, _, _, _ in g["tensors"].values():
            counts[typename(t)] = counts.get(typename(t), 0) + 1
        print(f"{label} = {pretty(g['path'])}")
        print(f"  GGUF v3, {len(g['tensors'])} tensors, {len(g['kv'])} metadata keys, "
              f"data at {g['data_start']:,}, size {g['size']:,} B")
        print(f"  types: " + ", ".join(f"{k} x{v}" for k, v in sorted(counts.items())))
    print("\nhashing tensor bytes (reads both files in full)")
    for label, g in (("A", a), ("B", b)):
        print(f"  {label} …", file=sys.stderr)
        g["hashes"] = hash_tensors(g)

    classes = classify(a, b)
    counts = {}
    for c in classes.values():
        counts[c] = counts.get(c, 0) + 1
    print("\nsummary")
    for tag in ("same", "differ", "mismatch", "only-A", "only-B"):
        print(f"  {tag:<9}{counts.get(tag, 0):>4}")
    print_listing(a, b, classes)

    print("\ngate")
    rows, problems, differ, _, meta_diff = check_gate(a, b, classes)
    for gid, result, detail in rows:
        print(f"  {gid}: {result:<4}  {detail}")
    print_metadata_diff(a, b, meta_diff)

    if problems:
        print("\nGATE FAILED; nothing written:")
        for p in problems:
            print(f"  {p}")
        return 1
    if args.dry_run:
        print(f"\ngate passed; would graft {len(differ)} tensors (dry run, nothing written)")
        return 0

    grafted = write_graft(a, b, args.out, differ)
    print(f"\nverify {pretty(args.out)} ({grafted:,} B replaced)")
    problems, size = verify(a, b, args.out, classes)
    with open(args.out, "rb") as f:
        digest = hashlib.sha256()
        left = size
        while left:
            chunk = f.read(min(CHUNK, left))
            if not chunk:
                break
            digest.update(chunk)
            left -= len(chunk)
    print(f"  size {size:,} B (A: {a['size']:,} B)")
    print(f"  sha256 {digest.hexdigest()}")
    if problems:
        print("VERIFY FAILED:")
        for p in problems:
            print(f"  {p}")
        return 1
    print(f"OK: {pretty(args.out)} = Nib-Pack layout with Prime v1.1's {len(differ)} changed tensors")
    return 0


if __name__ == "__main__":
    sys.exit(main())
