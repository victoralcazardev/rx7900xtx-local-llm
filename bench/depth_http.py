#!/usr/bin/env python3
"""Decode/prefill speed at context depths over an OpenAI-compatible chat endpoint.

Engine-agnostic: works against nib, maya, llama-server, Strata, or any server exposing
/v1/chat/completions. Each request is uncached (unique nonce prefix + repo docs repeated to
about --depth tokens). Reports median prompt_per_second and predicted_per_second.

--timing-mode picks the rate source for the WHOLE run, so every depth and A-B-A arm uses one:
  timings  server `timings` (llama.cpp family; default)
  sse      streamed request: pp = prompt_tokens / TTFT, tg = (completion_tokens - 1) / decode
           time, token counts from the final `usage` chunk (SSE chunks are never counted)
  auto     one unmeasured probe picks `timings` when the server returns both rates, else `sse`
Every rep is checked for a repetition loop (content + reasoning); `loops` > 0 warns on stderr.

usage: depth_http.py <port> --depths 512 8192 32768 131072 250000 [--gen 256] [--repeats 3]
       [--sampling '{"temperature":1.0,"top_k":256}'] [--chars-per-token 3.4] [--out FILE] [--label L]
       [--timing-mode {timings,sse,auto}]
"""
from __future__ import annotations

import argparse
import contextlib
import json
import pathlib
import statistics
import sys
import time
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
TEXT_KEYS = ("content", "reasoning_content", "reasoning")
PROBE_PROMPT = "Reply with one word: ready"


def corpus(docs_dir: pathlib.Path | None = None) -> str:
    base = docs_dir or (ROOT / "docs")
    return "\n\n".join(p.read_text(encoding="utf-8") for p in sorted(base.rglob("*.md")))


def is_looping(text: str, n: int = 8, min_grams: int = 50, thresh: float = 0.5) -> bool:
    """True when more than `thresh` of the word n-grams are repeats (needs > min_grams n-grams)."""
    words = (text or "").split()
    grams = [tuple(words[i:i + n]) for i in range(len(words) - n + 1)]
    return len(grams) > min_grams and 1 - len(set(grams)) / len(grams) > thresh


def message_text(msg: dict) -> str:
    return "".join(msg.get(k) or "" for k in TEXT_KEYS)


def parse_sse_stream(lines, t0: float, clock=time.perf_counter) -> dict:
    """Parse an OpenAI chat SSE stream. Rates need `usage` token counts; otherwise None."""
    parts, usage, t_first = [], None, None
    for raw in lines:
        line = (raw.decode("utf-8", "replace") if isinstance(raw, bytes) else raw).strip()
        if not line.startswith("data:"):
            continue  # blank lines, ": comment" keep-alives, event:/id: fields
        data = line[5:].strip()
        if data == "[DONE]":
            break
        chunk = json.loads(data)
        usage = chunk.get("usage") or usage
        for choice in chunk.get("choices") or []:
            text = message_text(choice.get("delta") or {})
            if text:
                if t_first is None:
                    t_first = clock()
                parts.append(text)
    t_end = clock()
    prompt_tokens = (usage or {}).get("prompt_tokens")
    gen = (usage or {}).get("completion_tokens")
    pp = tg = None
    if t_first is not None:
        if prompt_tokens and t_first - t0 > 0:
            pp = prompt_tokens / (t_first - t0)
        if gen is not None and gen > 1 and t_end - t_first > 0:
            tg = (gen - 1) / (t_end - t_first)
    return dict(text="".join(parts), prompt_tokens=prompt_tokens, gen=gen, pp=pp, tg=tg,
                t_first=t_first, t_end=t_end)


def summarize_rows(label: str, depth: int, rows: list[dict]) -> dict:
    pps = [x["pp"] for x in rows if x.get("pp") is not None]
    tgs = [x["tg"] for x in rows if x.get("tg") is not None]
    loops = sum(1 for x in rows if x.get("loop", False))
    if loops:
        print(f"WARNING: {label or 'run'} depth {depth}: {loops}/{len(rows)} reps look like a "
              "repetition loop; their rates are not representative.", file=sys.stderr)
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
        loops=loops,
        timing_source=rows[0].get("timing_source", "timings"),
    )


def chat(port: str, body: dict, mode: str) -> dict:
    """One request; returns a row dict with rates from `mode` ("timings" or "sse")."""
    if mode == "sse":
        body = dict(body, stream=True, stream_options={"include_usage": True})
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/v1/chat/completions",
        json.dumps(body).encode(),
        {"Content-Type": "application/json"},
    )
    t0 = time.perf_counter()
    with urllib.request.urlopen(req, timeout=3600) as resp:
        if mode == "sse":
            s = parse_sse_stream(resp, t0)
            return dict(prompt_tokens=s["prompt_tokens"], gen=s["gen"], pp=s["pp"], tg=s["tg"],
                        loop=is_looping(s["text"]), timing_source="sse")
        r = json.load(resp)
    t = r.get("timings") or {}
    return dict(
        prompt_tokens=r["usage"]["prompt_tokens"],
        gen=r["usage"]["completion_tokens"],
        pp=t.get("prompt_per_second"),
        tg=t.get("predicted_per_second"),
        mtp_tok_per_round=t.get("mtp_tok_per_round"),
        mtp_avg_accepted=t.get("mtp_avg_accepted"),
        loop=is_looping(message_text(r["choices"][0].get("message") or {})),
        timing_source="timings",
        timings=t,
    )


def pick_timing_mode(port: str, samp: dict) -> str:
    """Unmeasured probe: "timings" when the server reports both rates, else "sse"."""
    body = dict(messages=[{"role": "user", "content": PROBE_PROMPT}], max_tokens=4,
                reasoning_effort="none", **samp)
    t = chat(port, body, "timings")["timings"]
    ok = t.get("prompt_per_second") is not None and t.get("predicted_per_second") is not None
    return "timings" if ok else "sse"


def main(argv: list[str] | None = None) -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("port")
    ap.add_argument("--depths", type=int, nargs="+", required=True)
    ap.add_argument("--gen", type=int, default=256)
    ap.add_argument("--repeats", type=int, default=3)
    ap.add_argument("--sampling", default='{"temperature":1.0,"top_k":256}')
    ap.add_argument("--chars-per-token", type=float, default=3.4)
    ap.add_argument("--instruction", default="Continue the documentation above with a new section of at least 2,000 "
                    "words about tuning long-context inference.", help="request appended after the filler")
    ap.add_argument("--label", default="")
    ap.add_argument("--out")
    ap.add_argument("--timing-mode", choices=("timings", "sse", "auto"), default="timings")
    a = ap.parse_args(argv)
    base = corpus()
    samp = json.loads(a.sampling)
    mode = pick_timing_mode(a.port, samp) if a.timing_mode == "auto" else a.timing_mode
    with (open(a.out, "a", encoding="utf-8") if a.out else contextlib.nullcontext()) as out:
        for depth in a.depths:
            rows = []
            for _ in range(a.repeats):
                need = int(depth * a.chars_per_token)
                filler = (base * (need // len(base) + 1))[:need]
                prompt = (
                    f"Session {time.time_ns()}.\n\n{filler}\n\n{a.instruction}"
                )
                body = dict(
                    messages=[{"role": "user", "content": prompt}],
                    max_tokens=a.gen,
                    reasoning_effort="none",
                    **samp,
                )
                row = chat(a.port, body, mode)
                row.pop("timings", None)
                rows.append(row)
            res = summarize_rows(a.label, depth, rows)
            print(json.dumps(res), flush=True)
            if out:
                out.write(json.dumps(res) + "\n")
                out.flush()


if __name__ == "__main__":
    main()
