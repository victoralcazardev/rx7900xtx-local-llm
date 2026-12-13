"""Greedy, thinking-off prompts with cold-region needles; saves exact outputs for A/B comparison."""
import json, sys, time
sys.path.insert(0, str(__import__("pathlib").Path(__file__).parent))
from preempt import hay, body, post  # noqa: E402  (module body runs only under __main__ guard below)

arm = sys.argv[1]
res = []
for depth, fracs in ((240000, [0.03, 0.1, 0.25, 0.4]), (320000, [0.03, 0.1, 0.3, 0.5])):
    prompt, facts = hay(5000 + depth, depth, fracs)
    t = time.time()
    j, wall, _ = post(body(prompt, 200))
    c = j["choices"][0]["message"]["content"]
    res.append({"depth": depth, "prompt_n": j["timings"]["prompt_n"], "wall_s": round(wall, 1), "content": c,
                "needles": [(n, f, code in c) for n, code, f in facts]})
    print(json.dumps(res[-1]), flush=True)
json.dump(res, open(f"oracle_{arm}.json", "w"), indent=1)
