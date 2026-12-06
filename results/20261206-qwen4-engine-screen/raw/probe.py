#!/usr/bin/env python3
"""T1 body probe: does this engine accept reasoning_effort "none" (what bench/depth_http.py sends)
and does it return 200 with no reasoning text under the shared sampling body?

Sends two short requests, one with reasoning_effort "none" and one with "off", both with the
shared sampling JSON (card sampling + chat_template_kwargs enable_thinking=false).

usage: probe.py --port 8080 --label avalon --sampling '<json>' --out <raw>/avalon.probe.json
"""
from __future__ import annotations

import argparse
import json
import pathlib
import urllib.error
import urllib.request


def call(port: str, body: dict) -> dict:
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        json.dumps(body).encode(),
        {"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=600) as resp:
            raw = resp.read().decode("utf-8", "replace")
            status = resp.status
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", "replace")
        status = e.code
    except Exception as e:  # noqa: BLE001 - report every failure shape
        return {"status": None, "error": f"{type(e).__name__}: {e}"}
    rec = {"status": status}
    try:
        r = json.loads(raw)
    except json.JSONDecodeError:
        rec["body"] = raw[:800]
        return rec
    if status != 200:
        rec["error"] = (r.get("error") or {}).get("message", json.dumps(r)[:800])
        return rec
    msg = (r["choices"][0].get("message") or {})
    timings = r.get("timings") or {}
    rec.update(
        prompt_tokens=r["usage"]["prompt_tokens"],
        completion_tokens=r["usage"]["completion_tokens"],
        finish_reason=r["choices"][0].get("finish_reason"),
        reasoning_chars=len(msg.get("reasoning_content") or msg.get("reasoning") or ""),
        content=msg.get("content") or "",
        draft_n=timings.get("draft_n"),
        draft_n_accepted=timings.get("draft_n_accepted"),
    )
    return rec


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="8080")
    ap.add_argument("--label", required=True)
    ap.add_argument("--sampling", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    samp = json.loads(a.sampling)
    prompt = "Reply with one short sentence: what is 17 * 3?"
    res = {}
    for effort in ("none", "off"):
        body = dict(messages=[{"role": "user", "content": prompt}], max_tokens=48,
                    reasoning_effort=effort, **samp)
        res[effort] = call(a.port, body)
        res[effort]["request_extra"] = {"reasoning_effort": effort, **samp}
        print(json.dumps({"label": a.label, "effort": effort,
                          "status": res[effort].get("status"),
                          "error": res[effort].get("error"),
                          "reasoning_chars": res[effort].get("reasoning_chars"),
                          "content": (res[effort].get("content") or "")[:120]}), flush=True)
    out = pathlib.Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps({"label": a.label, "results": res}, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
