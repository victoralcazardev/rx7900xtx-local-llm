#!/usr/bin/env bash
# Single arm runner for Step 5 speculative decoding sweep on coding + copy/edit prompts.
# Usage: run_spec_arm.sh <label> <spec_type> <spec_n_max>
set -euo pipefail

label="$1"
spec_type="$2"
spec_n="$3"

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
ENGINE="${ENGINE:?set ENGINE to the Avalon build folder}"
MODEL="${MODEL:?set MODEL to the Qwen4 GGUF shard 1 path}"
OUT="$REPO/results/20261206-qwen4-flags-clean/raw/spec"
COND="$REPO/results/20261206-qwen4-flags-clean/raw/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

mkdir -p "$OUT"
export LD_LIBRARY_PATH="${ENGINE}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

procs="$(pgrep -a -x 'llama-server|nib|maya-ik2|ffmpeg' || true)"
cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
{
  echo "=== $(date -Iseconds) step5-$label (spec_type=$spec_type n=$spec_n) ==="
  echo "pgrep: ${procs:-NONE}"
  echo "power1_cap: $cap"
  echo "desktop_vram_MiB: $vram"
  free -h
} >> "$COND"

if pgrep -x ffmpeg >/dev/null; then echo "ABORT: ffmpeg running" >&2; exit 10; fi
if [[ "$cap" != "272000000" ]]; then echo "ABORT: power1_cap=$cap" >&2; exit 11; fi
if pgrep -x llama-server >/dev/null; then echo "ABORT: llama-server already running" >&2; exit 3; fi

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
INSTR_CODE="Write a self-contained Python 3.11 module (no prose before or after the code) implementing an in-memory LRU+TTL cache with thread-safe get/put/delete, hit/miss stats, and unittest tests."
INSTR_COPY="Quote verbatim the 'Flags and why' markdown table and the 'Open questions' section from the documentation above, then update the '-ub' note to '-b 4096 -ub 4096'."

pid=""; mon=""
cleanup() {
  [ -n "$mon" ] && kill "$mon" 2>/dev/null || true
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 60); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    kill -0 "$pid" 2>/dev/null && kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT

echo "desktop_vram_MiB=$vram spec_type=$spec_type spec_n=$spec_n" > "$OUT/$label.session.txt"
"$ENGINE/llama-server" -m "$MODEL" --host 127.0.0.1 --port 8080 \
  -c 262144 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
  -ctk q8_0 -ctv q8_0 \
  --spec-type "$spec_type" --spec-draft-n-max "$spec_n" \
  --temp 1.0 --top-k 20 --min-p 0.0 \
  --cache-ram 6144 -b 4096 -ub 4096 \
  > "$OUT/$label.server.log" 2>&1 &
pid=$!

( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$OUT/$label.vram.txt" &
mon=$!

ok=""
for i in $(seq 1 600); do
  curl -sf http://127.0.0.1:8080/health >/dev/null && { ok=1; break; }
  kill -0 "$pid" 2>/dev/null || break
  sleep 1
done
[ -z "$ok" ] && { echo "server not ready"; tail -20 "$OUT/$label.server.log"; exit 4; }
echo "ready_s=$i idle_vram_MiB=$(( $(cat "$VRAM_PATH") / 1048576 ))" >> "$OUT/$label.session.txt"

# 1. Greedy parity check (temperature=0, deterministic)
python3 - "$OUT/$label.greedy.json" <<'PY'
import json, sys, urllib.request
body = {
    "messages": [{"role": "user", "content": "Write a Python function fib(n) returning the n-th Fibonacci number iteratively. Code only."}],
    "max_tokens": 128,
    "temperature": 0.0,
    "seed": 42,
    "chat_template_kwargs": {"enable_thinking": False},
}
req = urllib.request.Request("http://127.0.0.1:8080/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
with urllib.request.urlopen(req, timeout=300) as resp:
    r = json.load(resp)
out = {
    "content": r["choices"][0]["message"].get("content"),
    "timings": r.get("timings"),
}
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    json.dump(out, fh, indent=2)
PY

# 2. Novel coding prompt at 33K and 259K
python3 "$REPO/bench/depth_http.py" 8080 \
  --depths 26938 209951 --gen 256 --repeats 2 \
  --chars-per-token 3.4 --timing-mode timings \
  --sampling "$SAMP" --instruction "$INSTR_CODE" \
  --label "${label}-code" --out "$OUT/$label.code.jsonl"

# 3. Copy/edit prompt at 33K and 259K
python3 "$REPO/bench/depth_http.py" 8080 \
  --depths 26938 209951 --gen 256 --repeats 2 \
  --chars-per-token 3.4 --timing-mode timings \
  --sampling "$SAMP" --instruction "$INSTR_COPY" \
  --label "${label}-copy" --out "$OUT/$label.copy.jsonl"

peak=$(sort -n "$OUT/$label.vram.txt" | tail -1)
echo "peak_vram_MiB=$(( peak / 1048576 )) free_MiB=$(( 24560 - peak / 1048576 ))" >> "$OUT/$label.session.txt"
cat "$OUT/$label.session.txt"
