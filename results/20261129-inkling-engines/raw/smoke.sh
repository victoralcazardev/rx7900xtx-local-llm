#!/usr/bin/env bash
# Start one maya-family arm, wait up to 5 min, ask one short question, print the answer and the engine log tail, stop.
# usage: smoke.sh <checkout> <arm>
R=$(cd "$(dirname "$0")" && pwd)
L=~/IA/rx7900xtx-local-llm/_tmp/r1129
cd "$1" || exit 1
HIP_VISIBLE_DEVICES=0 .venv/bin/python serve/server.py --engine maya --config "$R/$2.json" --tokenizer ik2/tokenizer \
  --host 127.0.0.1 --port 4444 > "$L/smoke-$2.log" 2>&1 &
pid=$!
for i in $(seq 1 100); do
  curl -sf -m 2 127.0.0.1:4444/v1/models >/dev/null && { echo UP after $((i*3))s; break; }
  kill -0 $pid 2>/dev/null || { echo DEAD; break; }
  sleep 3
done
curl -s -m 120 127.0.0.1:4444/v1/chat/completions -H 'content-type: application/json' \
  -d '{"messages":[{"role":"user","content":"What is 17*23? Answer in one sentence."}],"max_tokens":64,"reasoning_effort":"none","temperature":0}' \
  | python3 -c 'import json,sys; r=json.load(sys.stdin); print(repr(r["choices"][0]["message"].get("content")), r.get("timings"))'
tail -n 12 "$L/engine-$2.log"
kill -INT $pid; sleep 6; kill -9 $pid 2>/dev/null; pkill -9 -x maya-ik2; pkill -9 -x tintero; sleep 2
