#!/usr/bin/env bash
# Task 9: B7 four legs on Avalon main: embedded MTP / -md uncut / -md cut (--spec-draft-vocab) / embedded.
# Built from results/20261207-qwen4-avalon-rocm102-mtp1207/raw/run_task8_md.sh and this RUN's run_aba.sh.
# Required env: ENG, MODEL, MTP_Q8, VOCAB (int32 id list). Optional: VOCAB_IDS (expected id count).
# Run under: systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- bash <this>
set -euo pipefail
trap 'pkill -INT -x llama-server || true' EXIT

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW="$REPO/results/20261210-qwen4-avalon-main-b7/raw"
OUT="$RAW/b7"
COND="$RAW/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"
: "${ENG:?set ENG}" "${MODEL:?set MODEL}" "${MTP_Q8:?set MTP_Q8}" "${VOCAB:?set VOCAB}"
VOCAB_IDS="${VOCAB_IDS:-$(( $(stat -c %s "$VOCAB") / 4 ))}"
mkdir -p "$OUT"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
INSTR_CODE="Write a self-contained Python 3.11 module (no prose before or after the code) implementing an in-memory LRU+TTL cache with thread-safe get/put/delete, hit/miss stats, and unittest tests."
BASE_DESKTOP_VRAM=$(( $(cat "$VRAM_PATH") / 1048576 ))

swap_used_mib() { free -m | awk '/^(Swap|Inter)/{print $3}'; }
majflt() { [[ -r "/proc/$1/stat" ]] && awk '{print $12}' "/proc/$1/stat" || echo na; }
metric() { curl -sf http://127.0.0.1:8080/metrics | awk -v k="$1" '$1==k{print $2}'; }

guards() {
  local tag="$1" cap vram
  cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
  vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  { echo "=== $(date -Iseconds) b7 $tag ==="; echo "power1_cap: $cap"; echo "desktop_vram_MiB: $vram (baseline $BASE_DESKTOP_VRAM)"; free -h; } >> "$COND"
  pgrep -x ffmpeg >/dev/null && { echo "ABORT [$tag]: ffmpeg" >&2; exit 10; }
  [[ "$cap" == 272000000 ]] || { echo "ABORT [$tag]: power1_cap=$cap" >&2; exit 11; }
  (( vram - BASE_DESKTOP_VRAM <= 500 )) || { echo "ABORT [$tag]: desktop VRAM +$(( vram - BASE_DESKTOP_VRAM )) MiB" >&2; exit 12; }
  ! pgrep -x llama-server >/dev/null || { echo "ABORT [$tag]: server running" >&2; exit 3; }
}

stop() {
  local pid="$1" mon="$2"
  kill "$mon" 2>/dev/null || true
  kill -INT "$pid" 2>/dev/null || true
  for _ in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
  kill -TERM "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

# leg <label> <emb|md|mdcut>
leg() {
  local label="$1" kind="$2" pid mon i ok="" swap0
  guards "$label"
  local -a extra=()
  case "$kind" in
    md)    extra=(-md "$MTP_Q8" -ngld all -ctkd q8_0 -ctvd q8_0 -ubd 1024) ;;
    mdcut) extra=(-md "$MTP_Q8" -ngld all -ctkd q8_0 -ctvd q8_0 -ubd 1024 --spec-draft-vocab "$VOCAB") ;;
  esac
  swap0="$(swap_used_mib)"
  echo "kind=$kind extra=${extra[*]:-none} swap0_MiB=$swap0" > "$OUT/$label.session.txt"
  "$ENG/llama-server" -m "$MODEL" "${extra[@]}" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
    --temp 1.0 --top-k 20 --min-p 0.0 --cache-ram 6144 -b 4096 -ub 4096 \
    --spec-type draft-mtp --spec-draft-n-max 2 > "$OUT/$label.server.log" 2>&1 &
  pid=$!
  ( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$OUT/$label.vram.txt" &
  mon=$!
  for i in $(seq 1 300); do
    curl -sf http://127.0.0.1:8080/health >/dev/null && { ok=1; break; }
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if [[ -z "$ok" ]]; then echo "LEG_FAILED_LOAD $label" | tee -a "$OUT/$label.session.txt"; stop "$pid" "$mon"; return 1; fi

  if [[ "$kind" == mdcut ]]; then
    local n
    n="$(grep -o "MTP draft vocabulary '[^']*': [0-9]* tokens" "$OUT/$label.server.log" | grep -o '[0-9]* tokens' | cut -d' ' -f1 || true)"
    echo "cut_log_tokens=${n:-none} expected=$VOCAB_IDS" >> "$OUT/$label.session.txt"
    if [[ "$n" != "$VOCAB_IDS" ]]; then echo "ABORT_LEG $label: cut log tokens=${n:-none} != $VOCAB_IDS" | tee -a "$OUT/$label.session.txt"; stop "$pid" "$mon"; return 1; fi
  fi

  # Warm-up (discarded) so majflt counts steady state only
  timeout --signal=INT 300 python3 "$REPO/bench/depth_http.py" 8080 --depths 26938 --gen 32 --repeats 1 \
    --chars-per-token 3.4 --timing-mode timings --sampling "$SAMP" --label "$label-warm" --out "$OUT/$label.warm.jsonl" >/dev/null
  local maj0 d0 a0
  maj0="$(majflt "$pid")"; d0="$(metric llamacpp:spec_decode_num_draft_tokens_total)"; a0="$(metric llamacpp:spec_decode_num_accepted_tokens_total)"
  echo "majflt_after_warmup=$maj0 drafted0=${d0:-na} accepted0=${a0:-na}" >> "$OUT/$label.session.txt"

  timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 --depths 26938 204500 --gen 256 --repeats 2 \
    --chars-per-token 3.4 --timing-mode timings --sampling "$SAMP" --label "$label-prose" --out "$OUT/$label.prose.jsonl"
  timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 --depths 26938 204500 --gen 256 --repeats 2 \
    --chars-per-token 3.4 --timing-mode timings --sampling "$SAMP" --instruction "$INSTR_CODE" \
    --label "$label-code" --out "$OUT/$label.code.jsonl"

  local maj1 d1 a1 swap1 peak
  maj1="$(majflt "$pid")"; d1="$(metric llamacpp:spec_decode_num_draft_tokens_total)"; a1="$(metric llamacpp:spec_decode_num_accepted_tokens_total)"
  swap1="$(swap_used_mib)"
  peak=$(( $(sort -n "$OUT/$label.vram.txt" | tail -1) / 1048576 ))
  echo "majflt_end=$maj1 steady_majflt=$(( maj1 - maj0 )) drafted=$(( ${d1:-0} - ${d0:-0} )) accepted=$(( ${a1:-0} - ${a0:-0} )) swap1_MiB=$swap1 swap_delta_MiB=$(( swap1 - swap0 )) peak_vram_MiB=$peak free_MiB=$(( 24560 - peak ))" >> "$OUT/$label.session.txt"
  cat "$OUT/$label.session.txt"
  stop "$pid" "$mon"
  if (( swap1 - swap0 > 1024 )); then echo "ABORT_LEG $label: swap grew $(( swap1 - swap0 )) MiB" | tee -a "$OUT/$label.session.txt"; return 1; fi
}

leg emb1 emb
leg md-uncut md || echo "md-uncut leg aborted"
leg md-cut mdcut || echo "md-cut leg aborted"
leg emb2 emb
python3 "$RAW/b7_verdict.py" "$OUT" || echo "B7_REJECTED (kill rule)"
echo "B7_LEGS_COMPLETE"
