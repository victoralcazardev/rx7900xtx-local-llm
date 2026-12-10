#!/usr/bin/env python3
"""Task 9 kill rule over RUN/raw/b7/{emb1,md-uncut,md-cut,emb2}.{prose,code}.jsonl + .session.txt.

Noise per cell = |emb1 - emb2| / mean(emb1, emb2) (tg). The cut wins only if, at 259K code, it beats
mean(emb1, emb2) by more than max(3%, noise of that cell), loses no more than each prose cell's noise,
and keeps >= 2048 MiB free VRAM. Writes verdict.json next to the inputs; exit 0 = cut wins, 1 = rejected.
"""
import json
import pathlib
import sys

LEGS = ("emb1", "md-uncut", "md-cut", "emb2")


def load(d, leg, kind):
    p = d / f"{leg}.{kind}.jsonl"
    if not p.exists():
        return None
    return {r["depth"]: r for r in (json.loads(l) for l in p.read_text().splitlines() if l.strip())}


def session(d, leg):
    p = d / f"{leg}.session.txt"
    out = {}
    if p.exists():
        for tok in p.read_text().split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                out[k] = v
    return out


def judge(cells, free_mib):
    """cells: {(kind, depth): {leg: tg}} -> (wins, reasons)."""
    reasons, wins = [], True
    if free_mib is None or free_mib < 2048:
        wins = False
        reasons.append(f"free VRAM {free_mib} MiB < 2048")
    for (kind, depth), v in sorted(cells.items()):
        if v.get("md-cut") is None:
            return False, reasons + ["cut leg missing"]
        base = (v["emb1"] + v["emb2"]) / 2
        noise = abs(v["emb1"] - v["emb2"]) / base * 100
        delta = (v["md-cut"] - base) / base * 100
        reasons.append(f"{kind} {depth}: cut {delta:+.2f}% vs emb mean, noise {noise:.2f}%")
        if kind == "code" and depth == max(d for k, d in cells if k == "code"):
            if delta <= max(3.0, noise):
                wins = False
                reasons.append(f"  -> code 259K gain {delta:+.2f}% <= max(3%, {noise:.2f}%)")
        if kind == "prose" and delta < -noise:
            wins = False
            reasons.append(f"  -> prose loss {delta:+.2f}% beyond noise {noise:.2f}%")
    return wins, reasons


def main(d):
    d = pathlib.Path(d)
    cells = {}
    for kind in ("prose", "code"):
        for leg in LEGS:
            rows = load(d, leg, kind) or {}
            for depth, r in rows.items():
                cells.setdefault((kind, depth), {})[leg] = r["tg"]
    sess = {leg: session(d, leg) for leg in LEGS}
    free = sess["md-cut"].get("free_MiB")
    wins, reasons = judge(cells, int(free) if free else None)
    structural = None
    unc = sess["md-uncut"]
    if unc.get("steady_majflt") and ("code", 204500) in cells and cells[("code", 204500)].get("md-uncut"):
        v = cells[("code", 204500)]
        loss = (v["md-uncut"] - (v["emb1"] + v["emb2"]) / 2) / ((v["emb1"] + v["emb2"]) / 2) * 100
        structural = {"steady_majflt": int(unc["steady_majflt"]), "code_259k_loss_pct": round(loss, 2),
                      "structural": int(unc["steady_majflt"]) < 1000 and loss <= -10}
    res = {"cut_wins": wins, "reasons": reasons, "structural_md_penalty": structural,
           "cells_tg": {f"{k}-{dp}": v for (k, dp), v in sorted(cells.items())},
           "sessions": sess}
    (d / "verdict.json").write_text(json.dumps(res, indent=2) + "\n")
    print(json.dumps(res, indent=2))
    return 0 if wins else 1


if __name__ == "__main__":
    t = {("code", 204500): {"emb1": 100, "emb2": 100, "md-cut": 104}, ("prose", 204500): {"emb1": 100, "emb2": 102, "md-cut": 99.5}}
    assert judge(t, 3000)[0] is True
    t[("code", 204500)]["md-cut"] = 102.9
    assert judge(t, 3000)[0] is False
    sys.exit(main(sys.argv[1]))
