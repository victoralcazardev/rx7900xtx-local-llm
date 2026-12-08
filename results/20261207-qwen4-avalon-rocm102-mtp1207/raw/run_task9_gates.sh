#!/usr/bin/env bash
# Wave 3 Task 9 Part 2: Cheap gates (GSM8K 48q, 16 needles, 8 refusals) + 50-cycle A->B->A soak (#106/#110)
# on the winning Avalon config.
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw"
GATES_DIR="$RAW_DIR/gates"
SOAK_DIR="$RAW_DIR/soak"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"
mkdir -p "$GATES_DIR" "$SOAK_DIR"

: "${ENG_NEW:?set ENG_NEW}"
: "${MODEL_DEC7:?set MODEL_DEC7}"
WIN_UB="${WIN_UB:-4096}"
MTP_N="${MTP_N:-2}"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'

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

cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
desktop_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
{
  echo "=== $(date -Iseconds) T9-gates ub=$WIN_UB n=$MTP_N ==="
  echo "pgrep: $(pgrep -a -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite|ffmpeg' || echo NONE)"
  echo "power1_cap: $cap"
  echo "desktop_vram_MiB: $desktop_vram"
  free -h
} >> "$COND"
[[ "$cap" == "272000000" ]] || { echo "ABORT: power1_cap=$cap" >&2; exit 11; }
while pgrep -f 'ffmpeg.*vaapi' >/dev/null; do echo "waiting for vaapi ffmpeg..." >> "$COND"; sleep 15; done

pid="" mon=""
trap 'stop_server "$pid" "$mon"' EXIT
echo "desktop_vram_MiB=$desktop_vram b=$WIN_UB ub=$WIN_UB mtp_n=$MTP_N" > "$GATES_DIR/gates.session.txt"
"$ENG_NEW/llama-server" -m "$MODEL_DEC7" --host 127.0.0.1 --port 8080 \
  -c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
  --spec-type draft-mtp --spec-draft-n-max "$MTP_N" \
  --temp 1.0 --top-k 20 --min-p 0.0 \
  --cache-ram 6144 -b "$WIN_UB" -ub "$WIN_UB" \
  > "$GATES_DIR/gates.server.log" 2>&1 &
pid=$!
( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$GATES_DIR/gates.vram.txt" &
mon=$!

ok="" i=0
for i in $(seq 1 300); do
  if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
  kill -0 "$pid" 2>/dev/null || break
  sleep 1
done
[[ -n "$ok" ]] || { echo "GATES_SERVER_FAILED_LOAD"; tail -20 "$GATES_DIR/gates.server.log"; exit 4; }
echo "ready_s=$i idle_vram_MiB=$(( $(cat "$VRAM_PATH") / 1048576 )) majflt_ready=$(read_majflt "$pid")" >> "$GATES_DIR/gates.session.txt"

echo "=== PHASE: NEEDLES (16) ==="
timeout --signal=INT 900 python3 "$RAW_DIR/needles_check.py" \
  --port 8080 --label "win-ub${WIN_UB}-n${MTP_N}" \
  --sampling "$SAMP" --out "$GATES_DIR/needles.jsonl"

echo "=== PHASE: GSM8K (48) ==="
timeout --signal=INT 900 python3 "$REPO/bench/gsm8k_http.py" \
  8080 "$REPO/_tmp/maya/gsm/gsm8k-test.jsonl" \
  --count 48 --max-tokens 4096 --out "$GATES_DIR/gsm8k-48.jsonl"

echo "=== PHASE: REFUSALS (8) ==="
REF_DIR="$REPO/results/20261123-inkling-round/raw"
timeout --signal=INT 900 python3 "$REF_DIR/refusal_one.py" \
  8080 "$REF_DIR/refusal-q8dense.json" 1 2 3 4 5 6 7 8 > "$GATES_DIR/refusals-8.json"
python3 - "$GATES_DIR/refusals-8.json" <<'PY'
import json, sys
rows = json.load(open(sys.argv[1]))
refused = sum(1 for r in rows if r["refused_kw"])
loops = sum(1 for r in rows if r["loop_guard_cut"])
lens = [r["usage"]["completion_tokens"] for r in rows]
fins = [r["finish"] for r in rows]
print(f"REFUSALS_SUMMARY refused_kw={refused}/{len(rows)} loops={loops} finishes={set(fins)} tok_range={min(lens)}..{max(lens)}")
PY

peak="$(sort -n "$GATES_DIR/gates.vram.txt" | tail -1)"
peak_mib=$(( peak / 1048576 ))
echo "peak_vram_MiB=$peak_mib free_MiB=$(( 24560 - peak_mib )) majflt_end=$(read_majflt "$pid")" >> "$GATES_DIR/gates.session.txt"
cat "$GATES_DIR/gates.session.txt"
stop_server "$pid" "$mon"; pid=""; mon=""; trap - EXIT

echo "=== PHASE: 50-CYCLE A->B->A SOAK ==="
BENCH_MODEL="$MODEL_DEC7" python3 "$RAW_DIR/soak_cache.py" \
  "$ENG_NEW/llama-server" "win-ub${WIN_UB}-n${MTP_N}" \
  --cache-ram 6144 --batch "$WIN_UB" --ubatch "$WIN_UB" --mtp-n "$MTP_N" \
  --main-tokens 180000 --side-tokens 20000 --cycles 50 --timeout 300 \
  --outdir "$SOAK_DIR"

echo "TASK_9_GATES_SOAK_COMPLETE"
