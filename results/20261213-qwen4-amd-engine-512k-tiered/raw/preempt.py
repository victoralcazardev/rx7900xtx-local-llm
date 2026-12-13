"""A(depth) -> B(15K side) -> A again; needles at fixed fractions; streaming decode gaps on the 2nd A."""
import json, os, pathlib, random, sys, time, urllib.request
REPO = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "bench"))
WORDS = ("amber","basalt","cobalt","delta","ember","fjord","garnet","harbor","indigo","juniper")
POOL = [json.loads(l)["question"] for l in open(os.environ.get("GSM8K", REPO / "_tmp/maya/gsm/gsm8k-test.jsonl"))]
U = "http://127.0.0.1:8080/v1/chat/completions"

def hay(seed, depth, fracs, cpt=3.6):
    rng = random.Random(seed); parts = []; size = 0
    while size < depth * cpt:
        q = rng.choice(POOL); parts.append(q); size += len(q) + 2
    facts = []
    for i, f in sorted(enumerate(fracs), key=lambda x: -x[1]):
        name, code = WORDS[i], str(rng.randrange(10**5, 10**6))
        parts.insert(max(1, int(f * len(parts))), f"Note: the access code for the {name} vault is {code}.")
        facts.append((name, code, f))
    names = [n for n, _, _ in sorted(facts)]
    ask = ("Above is a long list of unrelated notes. Somewhere in it are access codes for these vaults: "
           + ", ".join(names) + ". Reply with one line per vault in the form `name: code`, nothing else.")
    return "\n\n".join(parts) + "\n\n" + ask, facts

def body(prompt, n=200, stream=False):
    return {"messages": [{"role": "user", "content": prompt}], "temperature": 0, "max_tokens": n,
            "chat_template_kwargs": {"enable_thinking": False}, "stream": stream}

def post(b, t=1800):
    r = urllib.request.Request(U, json.dumps(b).encode(), {"Content-Type": "application/json"})
    t0 = time.time()
    with urllib.request.urlopen(r, timeout=t) as f:
        if not b["stream"]:
            j = json.load(f); return j, time.time() - t0, []
        gaps, last, text, tim = [], None, "", None
        for line in f:
            line = line.strip()
            if not line.startswith(b"data:") or line == b"data: [DONE]": continue
            j = json.loads(line[5:])
            tim = j.get("timings") or tim
            d = (j.get("choices") or [{}])[0].get("delta", {}).get("content")
            if d:
                now = time.time()
                if last: gaps.append(now - last)
                last = now; text += d
        return {"choices": [{"message": {"content": text}}], "timings": tim}, time.time() - t0, gaps

def score(j, facts):
    c = j["choices"][0]["message"]["content"]
    return [(n, f, code in c) for n, code, f in facts]

def pct(xs, p):
    xs = sorted(xs); return round(1000 * xs[min(len(xs) - 1, int(p * len(xs)))], 1) if xs else None

if __name__ == "__main__":
    depth = int(sys.argv[1]); fracs = [float(x) for x in sys.argv[2].split(",")]; label = sys.argv[3]
    A, facts = hay(7000 + depth, depth, fracs)
    B, _ = hay(99, 15000, [0.5])
    out = {"label": label, "depth": depth, "fracs": fracs, "steps": []}
    for name, prompt, stream, n in (("A1", A, False, 200), ("B", B, False, 64), ("A2", A, True, 256)):
        ts0 = time.time()
        j, wall, gaps = post(body(prompt, n, stream))
        tm = j.get("timings") or {}
        out["steps"].append({"step": name, "ts0": ts0, "ts1": time.time(), "wall_s": round(wall, 2),
            "prompt_n": tm.get("prompt_n"), "cache_n": tm.get("cache_n"), "prompt_ms": tm.get("prompt_ms"),
            "parked": tm.get("parked"), "tg": tm.get("predicted_per_second"),
            "needles": score(j, facts) if name != "B" else None,
            "gap_p50_ms": pct(gaps, .5), "gap_p99_ms": pct(gaps, .99), "n_gaps": len(gaps),
            "timings": tm})
        print(json.dumps({k: v for k, v in out["steps"][-1].items() if k != "timings"}), flush=True)
    json.dump(out, open(f"preempt_{label}.json", "w"), indent=1)
