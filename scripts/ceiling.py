#!/usr/bin/env python3
"""Decode/prefill ceilings for one setup on measured hardware, as a [conservative, optimistic] range.

Input: versioned JSON profiles (`schema_version: 1`). Sizes ending in `_gb` are decimal GB; `bytes` holds
exact byte groups from scripts/gguf_bytes.py (`dense`, `experts`, `output`; `token_embd` is ignored: one row
per token). Decode bytes per step:
  dense + output + experts * (1 - (1 - top_k/n_experts)^T)      T = drafts + 1 tokens verified per step
  + (loop_passes - 1) * (looped_dense_gb + looped_experts_gb * union)   conservative only: re-read from VRAM;
                                                                  optimistic: at cache_bw_gbs, or free
  + kv_bytes_per_token * min(depth, kv_active_tokens_cap) + recurrent_state_gb (fixed per-step state)
  + draft_passes * (draft_layer_gb + draft_head_gb)
Step time = max(bytes / read_bw_gbs, kernels_per_step * graph_dispatch_us); tok/s = (1 + accept) / step time,
where `accept` is mean accepted drafts per step (scalar or per-depth dict). Prefill (weights only, attention
FLOPs excluded) = prefill_tflops * mfu / (2 * active_params_b). prefill_tflops never feeds decode.

usage: ceiling.py <profile.json> [...]     # one JSON object per profile on stdout, warnings on stderr
"""
from __future__ import annotations

import json
import pathlib
import sys

SCHEMA_VERSION = 1
WIDE = 2.0


def per_depth(value, depth: int):
    return value.get(str(depth)) if isinstance(value, dict) else value


def decode_step(p: dict, depth: int) -> dict:
    hw, arch, spec, b = p["hw"], p.get("arch", {}), p.get("spec") or {}, p["bytes"]
    t = spec.get("drafts", 0) + 1
    union = 1 - (1 - arch["top_k"] / arch["n_experts"]) ** t if b.get("experts") else 0.0
    main = (b.get("dense", 0) + b.get("output", 0) + b.get("experts", 0) * union) / 1e9
    loop = (arch.get("loop_passes", 1) - 1) * (arch.get("looped_dense_gb", 0)
                                                + arch.get("looped_experts_gb", 0) * union)
    cap = arch.get("kv_active_tokens_cap")
    kv = arch.get("kv_bytes_per_token", 0) * (min(depth, cap) if cap else depth) / 1e9
    kv += arch.get("recurrent_state_gb", 0)
    draft = spec.get("draft_passes", spec.get("drafts", 0)) * (spec.get("draft_layer_gb", 0)
                                                                + spec.get("draft_head_gb", 0))
    bw = hw["read_bw_gbs"]
    t_cons = (main + loop + kv + draft) / bw
    t_opt = (main + kv + draft) / bw + (loop / hw["cache_bw_gbs"] if hw.get("cache_bw_gbs") else 0)
    floor = None
    if arch.get("kernels_per_step") and hw.get("graph_dispatch_us"):
        floor = arch["kernels_per_step"] * hw["graph_dispatch_us"] * 1e-6
        t_cons, t_opt = max(t_cons, floor), max(t_opt, floor)
    accept = per_depth(spec.get("accept", 0), depth) if spec else 0
    if accept is None:  # a missing measurement is not zero accepted drafts
        raise ValueError(f"{p.get('name')}: spec.accept has no entry for depth {depth}")
    tokens = 1 + accept
    return dict(gb_per_step=dict(main=round(main, 3), loop=round(loop, 3), kv=round(kv, 3),
                                 draft=round(draft, 3)),
                tokens_per_step=round(tokens, 3),
                dispatch_floor_ms=None if floor is None else round(floor * 1e3, 3),
                dispatch_bound=floor is not None and floor >= (main + kv + draft) / bw,
                decode_tok_s=[round(tokens / t_cons, 1), round(tokens / t_opt, 1)])


def pct_range(actual: float, ceiling: list[float]) -> list[float]:
    """[low, high] % of ceiling: actual vs the optimistic, then the conservative ceiling."""
    return [round(100 * actual / ceiling[1], 1), round(100 * actual / ceiling[0], 1)]


def evaluate(p: dict) -> dict:
    if p.get("schema_version") != SCHEMA_VERSION:
        raise ValueError(f"{p.get('name')}: schema_version must be {SCHEMA_VERSION}")
    actual_d, actual_p = p.get("actual_decode", {}), p.get("actual_prefill", {})
    decode = {}
    for depth in p["depths"]:
        row = decode_step(p, depth)
        lo, hi = row["decode_tok_s"]
        row["bound_ratio"] = round(hi / lo, 3)
        row["wide_bound"] = hi / lo > WIDE
        if str(depth) in actual_d:
            row["actual"] = actual_d[str(depth)]
            row["pct_of_ceiling"] = pct_range(actual_d[str(depth)], row["decode_tok_s"])
        decode[str(depth)] = row
    out = dict(name=p["name"], decode=decode)
    hw, arch = p["hw"], p.get("arch", {})
    if hw.get("prefill_tflops") and arch.get("active_params_b"):
        pre = hw["prefill_tflops"] * 1e12 * hw.get("mfu", 1.0) / (2 * arch["active_params_b"] * 1e9)
        out["prefill_tok_s"] = round(pre)
        out["prefill_pct"] = {d: round(100 * v / pre, 1) for d, v in actual_p.items()}
    return out


def main(argv: list[str] | None = None) -> int:
    paths = argv if argv is not None else sys.argv[1:]
    if not paths:
        print(__doc__, file=sys.stderr)
        return 2
    for path in paths:
        res = evaluate(json.loads(pathlib.Path(path).read_text(encoding="utf-8")))
        for depth, row in res["decode"].items():
            if row["wide_bound"]:
                print(f"WIDE_BOUND (>{WIDE}x): {res['name']} at {depth}: {row['decode_tok_s']} tok/s; "
                      "report the range, never a single % of ceiling", file=sys.stderr)
        print(json.dumps(res))
    return 0


if __name__ == "__main__":
    sys.exit(main())
