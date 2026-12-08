#!/usr/bin/env bash
# Compare GSM8K 192q between Avalon 2526ed9b4 (ROCm 10.2, MTP 1207) and Avalon fb78456b1 (ROCm 10.1, Dec 6)
# plus no-MTP greedy parity check on Q12 and Q36.
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
OUT_DIR="$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw/gates"
mkdir -p "$OUT_DIR"

: "${ENG_NEW:?set ENG_NEW}"
: "${ENG_OLD:?set ENG_OLD}"
: "${MODEL_DEC7:?set MODEL_DEC7}"
: "${MODEL_DEC6:?set MODEL_DEC6}"

stop_server() {
  local pid="$1"
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -0 "$pid" 2>/dev/null && { kill -TERM "$pid" 2>/dev/null || true; sleep 3; }
    wait "$pid" 2>/dev/null || true
  fi
}

run_gsm() {
  local label="$1" eng="$2" model="$3" count="$4"
  shift 4
  local pid=""
  trap 'stop_server "$pid"' EXIT
  "$eng/llama-server" -m "$model" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
    --temp 1.0 --top-k 20 --min-p 0.0 --cache-ram 6144 -b 4096 -ub 4096 "$@" \
    > "$OUT_DIR/${label}.server.log" 2>&1 &
  pid=$!
  local ok=""
  for _ in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  [[ -n "$ok" ]] || { echo "FAIL_LOAD $label"; tail -20 "$OUT_DIR/${label}.server.log"; exit 4; }

  echo "=== GSM8K $label (count=$count) ==="
  timeout --signal=INT 1200 python3 "$REPO/bench/gsm8k_http.py" \
    8080 "$REPO/_tmp/maya/gsm/gsm8k-test.jsonl" \
    --count "$count" --max-tokens 4096 --out "$OUT_DIR/${label}.gsm.jsonl"

  stop_server "$pid"; pid=""; trap - EXIT
}

# 1) New Avalon 2526ed9b4 + MTP 1207 (n=2): 192 questions
run_gsm "new-2526ed9b4-n2-192" "$ENG_NEW" "$MODEL_DEC7" 192 --spec-type draft-mtp --spec-draft-n-max 2

# 2) Old Avalon fb78456b1 + Dec 6 (n=2): 192 questions
run_gsm "old-fb78456b1-n2-192" "$ENG_OLD" "$MODEL_DEC6" 192 --spec-type draft-mtp --spec-draft-n-max 2

# 3) New Avalon 2526ed9b4 WITHOUT MTP on first 48 questions (verifies MTP != source of Q12/Q36 diff)
run_gsm "new-2526ed9b4-nomtp-48" "$ENG_NEW" "$MODEL_DEC7" 48

echo "GSM192_COMPARE_COMPLETE"
