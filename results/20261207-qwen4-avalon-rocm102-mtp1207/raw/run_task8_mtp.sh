#!/usr/bin/env bash
# Wave 3 Task 8 Part 2: Embedded MTP 2026-12-07 sweep (n=1, 2, 3, 4) on Avalon 2526ed9b4 ROCm 10.2.
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw"
MTP_DIR="$RAW_DIR/mtp"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

: "${ENG_NEW:?set ENG_NEW}"
: "${MODEL_DEC7:?set MODEL_DEC7}"

mkdir -p "$MTP_DIR"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
INSTR_CODE="Write a self-contained Python 3.11 module (no prose before or after the code) implementing an in-memory LRU+TTL cache with thread-safe get/put/delete, hit/miss stats, and unittest tests."
INSTR_COPY="Quote verbatim the 'Flags and why' markdown table and the 'Open questions' section from the documentation above, then update the '-ub' note to '-b 4096 -ub 4096'."

BASE_DESKTOP_VRAM=$(( $(cat "$VRAM_PATH") / 1048576 ))

log_conditions() {
  local tag="$1"
  local procs cap vram
  procs="$(pgrep -a -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite|ffmpeg' || true)"
  cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
  vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  {
    echo "=== $(date -Iseconds) $tag ==="
    echo "pgrep: ${procs:-NONE}"
    echo "power1_cap: $cap"
    echo "desktop_vram_MiB: $vram (part2_baseline: $BASE_DESKTOP_VRAM)"
    free -h
  } >> "$COND"
  if pgrep -x ffmpeg >/dev/null; then echo "ABORT [$tag]: ffmpeg active" >&2; exit 10; fi
  if [[ "$cap" != "272000000" ]]; then echo "ABORT [$tag]: power1_cap=$cap" >&2; exit 11; fi
  if (( vram - BASE_DESKTOP_VRAM > 500 )); then echo "ABORT [$tag]: desktop VRAM jumped +$(( vram - BASE_DESKTOP_VRAM )) MiB" >&2; exit 12; fi
  if pgrep -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite' >/dev/null; then echo "ABORT [$tag]: GPU server running" >&2; exit 3; fi
}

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
  pgrep -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite' >/dev/null && { echo "ERROR: GPU server still alive" >&2; exit 13; } || true
}

run_mtp_arm() {
  local label="$1"; shift
  log_conditions "$label"
  local desktop_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local pid="" mon=""
  trap 'stop_server "$pid" "$mon"' RETURN

  echo "desktop_vram_MiB=$desktop_vram engine=$(basename "$ENG_NEW") model=$(basename "$MODEL_DEC7") extra=$*" > "$MTP_DIR/$label.session.txt"
  "$ENG_NEW/llama-server" -m "$MODEL_DEC7" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 \
    -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
    --temp 1.0 --top-k 20 --min-p 0.0 \
    --cache-ram 6144 -b 4096 -ub 4096 \
    "$@" \
    > "$MTP_DIR/$label.server.log" 2>&1 &
  pid=$!

  ( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$MTP_DIR/$label.vram.txt" &
  mon=$!

  local ok="" i=0
  for i in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  [ -n "$ok" ] || { echo "ERROR [$label]: server not ready" >&2; tail -30 "$MTP_DIR/$label.server.log" >&2 || true; exit 4; }

  local idle_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local maj_ready
  maj_ready="$(read_majflt "$pid")"
  echo "ready_s=$i idle_vram_MiB=$idle_vram majflt_ready=$maj_ready" >> "$MTP_DIR/$label.session.txt"

  timeout --signal=INT 120 python3 - "$MTP_DIR/$label.greedy.json" <<'PY'
import json, sys, urllib.request
body = {
    "messages": [{"role": "user", "content": "Write a Python function fib(n) returning the n-th Fibonacci number iteratively. Code only."}],
    "max_tokens": 128,
    "temperature": 0.0,
    "seed": 42,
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

  local maj_end peak peak_mib free_mib
  maj_end="$(read_majflt "$pid")"
  peak="$(sort -n "$MTP_DIR/$label.vram.txt" | tail -1)"
  peak_mib=$(( peak / 1048576 ))
  free_mib=$(( 24560 - peak_mib ))
  echo "peak_vram_MiB=$peak_mib free_MiB=$free_mib majflt_end=$maj_end" >> "$MTP_DIR/$label.session.txt"
  echo "majflt[$label]: ready=$maj_ready end=$maj_end peak_vram_MiB=$peak_mib free_MiB=$free_mib" >> "$COND"
  cat "$MTP_DIR/$label.session.txt"
  stop_server "$pid" "$mon"
  pid=""; mon=""
  trap - RETURN
}

for n in 1 2 3 4; do
  run_mtp_arm "emb-n${n}" --spec-type draft-mtp --spec-draft-n-max "$n"
done

python3 - "$MTP_DIR" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
greedies = {g.stem: json.loads(g.read_text())["content"] for g in sorted(d.glob("emb-n*.greedy.json"))}
base_k = next(iter(greedies))
for k, v in greedies.items():
    print(f"GREEDY {k}: identical_to_{base_k}={v == greedies[base_k]} len={len(v or '')}")
for n in (1, 2, 3, 4):
    arm = f"emb-n{n}"
    code = {r["depth"]: r for r in (json.loads(l) for l in (d / f"{arm}.code.jsonl").read_text().splitlines() if l.strip())}
    copy = {r["depth"]: r for r in (json.loads(l) for l in (d / f"{arm}.copy.jsonl").read_text().splitlines() if l.strip())}
    sess = (d / f"{arm}.session.txt").read_text().splitlines()[-1]
    print(f"ARM {arm}: code 33K={code[26938]['tg']:.2f} 259K={code[209951]['tg']:.2f} (pp {code[26938]['pp']:.0f}/{code[209951]['pp']:.0f}) | copy 33K={copy[26938]['tg']:.2f} 259K={copy[209951]['tg']:.2f} | loops={code[26938]['loops']}+{code[209951]['loops']}+{copy[26938]['loops']}+{copy[209951]['loops']} | {sess}")
PY
echo "TASK_8_PART2_COMPLETE"
