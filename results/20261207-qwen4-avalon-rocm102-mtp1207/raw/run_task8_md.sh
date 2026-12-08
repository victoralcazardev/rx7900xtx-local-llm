#!/usr/bin/env bash
# Wave 3 Task 8 Part 3: Conditional external -md Q8_0 MTP 2026-12-07 test (n=2, then 3,4 only if >=2048 MiB free).
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw"
MTP_DIR="$RAW_DIR/mtp"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

: "${ENG_NEW:?set ENG_NEW}"
: "${MODEL_DEC7:?set MODEL_DEC7}"
: "${MTP_Q8:?set MTP_Q8}"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
INSTR_CODE="Write a self-contained Python 3.11 module (no prose before or after the code) implementing an in-memory LRU+TTL cache with thread-safe get/put/delete, hit/miss stats, and unittest tests."
INSTR_COPY="Quote verbatim the 'Flags and why' markdown table and the 'Open questions' section from the documentation above, then update the '-ub' note to '-b 4096 -ub 4096'."

read_majflt() { [[ -r "/proc/$1/stat" ]] && awk '{print $12}' "/proc/$1/stat" || echo "na"; }

stop_server() {
  local pid="$1" mon="$2"
  [ -n "$mon" ] && kill "$mon" 2>/dev/null || true
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -0 "$pid" 2>/dev/null && { kill -TERM "$pid" 2>/dev/null || true; sleep 3; }
    wait "$pid" 2>/dev/null || true
  fi
}

for n in 2 3 4; do
  label="md-q8-gpu-n${n}"
  cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
  desktop_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  {
    echo "=== $(date -Iseconds) $label ==="
    echo "pgrep: $(pgrep -a -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite|ffmpeg' || echo NONE)"
    echo "power1_cap: $cap"
    echo "desktop_vram_MiB: $desktop_vram"
    free -h
  } >> "$COND"
  [[ "$cap" == "272000000" ]] || { echo "ABORT: power1_cap=$cap" >&2; exit 11; }
  pgrep -x ffmpeg >/dev/null && { echo "ABORT: ffmpeg active" >&2; exit 10; } || true

  pid="" mon=""
  trap 'stop_server "$pid" "$mon"' EXIT
  echo "desktop_vram_MiB=$desktop_vram extra=-md Q8_0 -ngld all -ctkd q8_0 -ctvd q8_0 -ubd 1024 n=$n" > "$MTP_DIR/$label.session.txt"
  "$ENG_NEW/llama-server" -m "$MODEL_DEC7" -md "$MTP_Q8" -ngld all --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 -ctkd q8_0 -ctvd q8_0 -ubd 1024 \
    -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
    --spec-type draft-mtp --spec-draft-n-max "$n" \
    --temp 1.0 --top-k 20 --min-p 0.0 \
    --cache-ram 6144 -b 4096 -ub 4096 \
    > "$MTP_DIR/$label.server.log" 2>&1 &
  pid=$!
  ( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$MTP_DIR/$label.vram.txt" &
  mon=$!

  ok="" i=0
  for i in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if [ -z "$ok" ]; then
    echo "MD_Q8_FAILED_LOAD n=$n" | tee -a "$MTP_DIR/$label.session.txt"
    tail -20 "$MTP_DIR/$label.server.log" || true
    stop_server "$pid" "$mon"; pid=""; mon=""; trap - EXIT
    break
  fi
  idle_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  maj_ready="$(read_majflt "$pid")"
  idle_free=$(( 24560 - idle_vram ))
  echo "ready_s=$i idle_vram_MiB=$idle_vram idle_free_MiB=$idle_free majflt_ready=$maj_ready" >> "$MTP_DIR/$label.session.txt"

  # Check if even idle VRAM already breaches 2048 MiB free gate (<1.5 GiB would risk OOM during 260K prefill)
  if (( idle_free < 1536 )); then
    echo "MD_Q8_STOP_VRAM_TIGHT n=$n idle_vram_MiB=$idle_vram idle_free_MiB=$idle_free (<1536 MiB)" | tee -a "$MTP_DIR/$label.session.txt"
    stop_server "$pid" "$mon"; pid=""; mon=""; trap - EXIT
    break
  fi

  timeout --signal=INT 120 python3 - "$MTP_DIR/$label.greedy.json" <<'PY'
import json, sys, urllib.request
body = {
    "messages": [{"role": "user", "content": "Write a Python function fib(n) returning the n-th Fibonacci number iteratively. Code only."}],
    "max_tokens": 128, "temperature": 0.0, "seed": 42,
    "chat_template_kwargs": {"enable_thinking": False},
}
req = urllib.request.Request("http://127.0.0.1:8080/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
with urllib.request.urlopen(req, timeout=120) as resp:
    r = json.load(resp)
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    json.dump({"content": r["choices"][0]["message"].get("content"), "timings": r.get("timings")}, fh, indent=2)
PY

  timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
    --depths 26938 209951 --gen 256 --repeats 2 \
    --chars-per-token 3.4 --timing-mode timings \
    --sampling "$SAMP" --instruction "$INSTR_CODE" \
    --label "${label}-code" --out "$MTP_DIR/$label.code.jsonl"

  timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
    --depths 26938 209951 --gen 256 --repeats 2 \
    --chars-per-token 3.4 --timing-mode timings \
    --sampling "$SAMP" --instruction "$INSTR_COPY" \
    --label "${label}-copy" --out "$MTP_DIR/$label.copy.jsonl"

  maj_end="$(read_majflt "$pid")"
  peak="$(sort -n "$MTP_DIR/$label.vram.txt" | tail -1)"
  peak_mib=$(( peak / 1048576 ))
  free_mib=$(( 24560 - peak_mib ))
  echo "peak_vram_MiB=$peak_mib free_MiB=$free_mib majflt_end=$maj_end" >> "$MTP_DIR/$label.session.txt"
  cat "$MTP_DIR/$label.session.txt"
  stop_server "$pid" "$mon"; pid=""; mon=""; trap - EXIT

  if (( free_mib < 2048 )); then
    echo "MD_Q8_FAIL_FREE_GATE n=$n free_MiB=$free_mib (<2048 MiB); skipping higher n" | tee -a "$COND"
    break
  fi
done
echo "TASK_8_PART3_COMPLETE"
