#!/usr/bin/env bash
# Wave 3 Task 9 Part 1: -b/-ub sweep (4096 vs 8192 vs 16384) with winning embedded MTP n=2.
# Skips/disqualifies any size leaving <2048 MiB free card-wide VRAM. Always keeps MTP enabled (#108).
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw"
UB_DIR="$RAW_DIR/ubatch"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"
mkdir -p "$UB_DIR"

: "${ENG_NEW:?set ENG_NEW}"
: "${MODEL_DEC7:?set MODEL_DEC7}"
MTP_N="${MTP_N:-2}"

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

for ub in 4096 8192 16384; do
  label="ub-${ub}"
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
  echo "desktop_vram_MiB=$desktop_vram b=$ub ub=$ub mtp_n=$MTP_N" > "$UB_DIR/$label.session.txt"
  "$ENG_NEW/llama-server" -m "$MODEL_DEC7" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
    --spec-type draft-mtp --spec-draft-n-max "$MTP_N" \
    --temp 1.0 --top-k 20 --min-p 0.0 \
    --cache-ram 6144 -b "$ub" -ub "$ub" \
    > "$UB_DIR/$label.server.log" 2>&1 &
  pid=$!
  ( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$UB_DIR/$label.vram.txt" &
  mon=$!

  ok="" i=0
  for i in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if [ -z "$ok" ]; then
    echo "UB_FAILED_LOAD ub=$ub" | tee -a "$UB_DIR/$label.session.txt"
    tail -20 "$UB_DIR/$label.server.log" || true
    stop_server "$pid" "$mon"; pid=""; mon=""; trap - EXIT
    break
  fi

  idle_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  idle_free=$(( 24560 - idle_vram ))
  maj_ready="$(read_majflt "$pid")"
  echo "ready_s=$i idle_vram_MiB=$idle_vram idle_free_MiB=$idle_free majflt_ready=$maj_ready" >> "$UB_DIR/$label.session.txt"

  if (( idle_free < 2048 )); then
    echo "UB_SKIP_VRAM ub=$ub idle_vram_MiB=$idle_vram idle_free_MiB=$idle_free (<2048 MiB)" | tee -a "$UB_DIR/$label.session.txt"
    stop_server "$pid" "$mon"; pid=""; mon=""; trap - EXIT
    break
  fi

  timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
    --depths 26938 209951 --gen 256 --repeats 2 \
    --chars-per-token 3.4 --timing-mode timings \
    --sampling "$SAMP" --instruction "$INSTR_CODE" \
    --label "${label}-code" --out "$UB_DIR/$label.code.jsonl"

  timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
    --depths 26938 209951 --gen 256 --repeats 2 \
    --chars-per-token 3.4 --timing-mode timings \
    --sampling "$SAMP" --instruction "$INSTR_COPY" \
    --label "${label}-copy" --out "$UB_DIR/$label.copy.jsonl"

  maj_end="$(read_majflt "$pid")"
  peak="$(sort -n "$UB_DIR/$label.vram.txt" | tail -1)"
  peak_mib=$(( peak / 1048576 ))
  free_mib=$(( 24560 - peak_mib ))
  echo "peak_vram_MiB=$peak_mib free_MiB=$free_mib majflt_end=$maj_end" >> "$UB_DIR/$label.session.txt"
  cat "$UB_DIR/$label.session.txt"
  stop_server "$pid" "$mon"; pid=""; mon=""; trap - EXIT

  if (( free_mib < 2048 )); then
    echo "UB_FAIL_PEAK_VRAM ub=$ub free_MiB=$free_mib (<2048 MiB); skipping larger ub" | tee -a "$COND"
    break
  fi
done
echo "TASK_9_UBATCH_COMPLETE"
