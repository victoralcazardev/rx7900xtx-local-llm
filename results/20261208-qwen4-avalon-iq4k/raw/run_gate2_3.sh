#!/usr/bin/env bash
# Wave 2 Task 4 Gates 2 & 3: 260K speed (prose+code+copy), --cache-ram A->B->A (4096 / 6144),
# and Quality/Refusal gates (16 needles, GSM8K 48q, 8 refusals) for Qwen4-35B-A3B-Avalon-IQ4K
# on Avalon bd30fae5f (ROCm 10.2.0).
#
# Required env: ENG, MODEL, MTP_Q8
# Run under: systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- bash <this>
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261208-qwen4-avalon-iq4k/raw"
G2_DIR="$RAW_DIR/gate2"
G3_DIR="$RAW_DIR/gate3"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

: "${ENG:?set ENG}"
: "${MODEL:?set MODEL}"
: "${MTP_Q8:?set MTP_Q8}"

mkdir -p "$G2_DIR" "$G3_DIR"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
INSTR_CODE="Write a self-contained Python 3.11 module (no prose before or after the code) implementing an in-memory LRU+TTL cache with thread-safe get/put/delete, hit/miss stats, and unittest tests."
INSTR_COPY="Quote verbatim the 'Flags and why' markdown table and the 'Open questions' section from the documentation above, then update the '-ub' note to '-b 4096 -ub 4096'."

BASE_DESKTOP_VRAM=$(( $(cat "$VRAM_PATH") / 1048576 ))

zram_used_mib() { awk '$1 ~ /zram0/ {print int($4/1024)}' /proc/swaps 2>/dev/null || echo 0; }
mem_avail_mib() { awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo; }
proc_rss_anon_mib() { awk '/^RssAnon:/ {print int($2/1024)}' "/proc/$1/status" 2>/dev/null || echo 0; }
proc_vmswap_mib() { awk '/^VmSwap:/ {print int($2/1024)}' "/proc/$1/status" 2>/dev/null || echo 0; }
read_majflt() { [[ -r "/proc/$1/stat" ]] && awk '{print $12}' "/proc/$1/stat" || echo 0; }
proc_vram_mib() {
  python3 - "$1" <<'PY'
import glob, sys
best = 0
for p in glob.glob(f"/proc/{sys.argv[1]}/fdinfo/*"):
    try: txt = open(p).read()
    except OSError: continue
    for line in txt.splitlines():
        if line.startswith("drm-memory-vram:"):
            parts = line.split()
            val = int(parts[1])
            mib = val // 1024 if (len(parts) > 2 and parts[2] == "KiB") else val
            best = max(best, mib)
print(best)
PY
}

log_conditions() {
  local tag="$1"
  local procs cap vram zram_m
  procs="$(pgrep -a -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite|ffmpeg' || true)"
  cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
  vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  zram_m="$(zram_used_mib)"
  {
    echo "=== $(date -Iseconds) $tag ==="
    echo "pgrep: ${procs:-NONE}"
    echo "power1_cap: $cap"
    echo "desktop_vram_MiB: $vram (baseline: $BASE_DESKTOP_VRAM)"
    echo "zram0_used_MiB: $zram_m mem_avail_MiB: $(mem_avail_mib)"
    free -h
    swapon --show
  } >> "$COND"
  if pgrep -x ffmpeg >/dev/null; then echo "ABORT [$tag]: ffmpeg active" >&2; exit 10; fi
  if [[ "$cap" != "272000000" ]]; then echo "ABORT [$tag]: power1_cap=$cap" >&2; exit 11; fi
  if (( vram - BASE_DESKTOP_VRAM > 500 )); then echo "ABORT [$tag]: desktop VRAM jumped" >&2; exit 12; fi
  if pgrep -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite' >/dev/null; then echo "ABORT [$tag]: GPU server active" >&2; exit 3; fi
}

stop_server() {
  local pid="$1" mon="$2"
  [ -n "$mon" ] && kill "$mon" 2>/dev/null || true
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    if kill -0 "$pid" 2>/dev/null; then kill -TERM "$pid" 2>/dev/null || true; sleep 3; fi
    wait "$pid" 2>/dev/null || true
  fi
  if pgrep -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite' >/dev/null; then
    echo "ERROR: GPU server still alive after teardown" >&2; exit 13
  fi
  if ss -tln 2>/dev/null | grep -q ':8080 '; then sleep 2; fi
}

start_iq4k() {
  local outdir="$1" label="$2" cache_ram="$3" fitt="$4"
  log_conditions "$label"
  DESKTOP_VRAM=$(( $(cat "$VRAM_PATH") / 1048576 ))
  ZRAM_BASE="$(zram_used_mib)"
  echo "desktop_vram_MiB=$DESKTOP_VRAM zram_base_MiB=$ZRAM_BASE cache_ram=$cache_ram fitt=$fitt" > "$outdir/$label.session.txt"

  "$ENG/llama-server" -m "$MODEL" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 \
    -fa on -np 1 --ctx-checkpoints 10 --metrics \
    --fit-target "$fitt" \
    --temp 1.0 --top-k 20 --min-p 0.0 \
    --cache-ram "$cache_ram" -b 4096 -ub 4096 \
    -md "$MTP_Q8" --spec-type draft-mtp --spec-draft-n-max 2 \
    -ubd 1024 -ctkd q8_0 -ctvd q8_0 \
    > "$outdir/$label.server.log" 2>&1 &
  SRV_PID=$!

  ( while kill -0 "$SRV_PID" 2>/dev/null; do
      echo "$(cat "$VRAM_PATH") $(zram_used_mib) $(mem_avail_mib) $(proc_rss_anon_mib "$SRV_PID") $(proc_vmswap_mib "$SRV_PID")"
      sleep 1
    done ) > "$outdir/$label.mon.txt" &
  MON_PID=$!

  local ok="" i=0
  for i in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$SRV_PID" 2>/dev/null || break
    sleep 1
  done
  if [ -z "$ok" ]; then
    echo "FAIL [$label]: server did not become ready" >&2
    tail -30 "$outdir/$label.server.log" >&2 || true
    return 1
  fi
  MAJ_READY="$(read_majflt "$SRV_PID")"
  echo "ready_s=$i idle_vram_MiB=$(( $(cat "$VRAM_PATH") / 1048576 )) proc_vram_ready_MiB=$(proc_vram_mib "$SRV_PID") zram_ready_MiB=$(zram_used_mib) mem_avail_ready_MiB=$(mem_avail_mib) rss_anon_ready_MiB=$(proc_rss_anon_mib "$SRV_PID") majflt_ready=$MAJ_READY" >> "$outdir/$label.session.txt"
}

finish_iq4k() {
  local outdir="$1" label="$2"
  local maj_end="$(read_majflt "$SRV_PID")"
  local pvram_end="$(proc_vram_mib "$SRV_PID")"
  local peak_vram_b="$(awk 'BEGIN{m=0} {if($1+0>m) m=$1+0} END{print m}' "$outdir/$label.mon.txt")"
  local peak_vram_mib=$(( peak_vram_b / 1048576 ))
  local free_min_mib=$(( 24560 - peak_vram_mib ))
  local peak_zram="$(awk 'BEGIN{m=0} {if($2+0>m) m=$2+0} END{print m}' "$outdir/$label.mon.txt")"
  local min_avail="$(awk 'BEGIN{m=999999} {if($3+0<m && $3+0>0) m=$3+0} END{print m}' "$outdir/$label.mon.txt")"
  local peak_rss="$(awk 'BEGIN{m=0} {if($4+0>m) m=$4+0} END{print m}' "$outdir/$label.mon.txt")"
  local peak_swap="$(awk 'BEGIN{m=0} {if($5+0>m) m=$5+0} END{print m}' "$outdir/$label.mon.txt")"
  echo "peak_vram_MiB=$peak_vram_mib proc_vram_end_MiB=$pvram_end free_min_MiB=$free_min_mib peak_zram_MiB=$peak_zram zram_peak_delta_MiB=$((peak_zram - ZRAM_BASE)) min_mem_avail_MiB=$min_avail peak_rss_anon_MiB=$peak_rss peak_vmswap_MiB=$peak_swap majflt_end=$maj_end majflt_delta=$((maj_end - MAJ_READY))" >> "$outdir/$label.session.txt"
  cat "$outdir/$label.session.txt"
  grep -iE '\[mem\]|draft acceptance|MoE expert cache' "$outdir/$label.server.log" | tail -n 15 || true
  stop_server "$SRV_PID" "$MON_PID"
  SRV_PID=""; MON_PID=""
}

SRV_PID=""; MON_PID=""
trap 'stop_server "$SRV_PID" "$MON_PID"' EXIT

echo "=== GATE 2A: 33K & 260K Speed (prose + code + copy, --cache-ram 0, --fit-target 1800) ==="
start_iq4k "$G2_DIR" "g2a-speed" 0 1800

timeout --signal=INT 300 python3 "$REPO/bench/depth_http.py" 8080 \
  --depths 26938 --gen 128 --repeats 1 \
  --chars-per-token 3.4 --timing-mode timings \
  --sampling "$SAMP" --label "g2a-warm" --out "$G2_DIR/g2a-warm.jsonl"

timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
  --depths 26938 207500 --gen 256 --repeats 2 \
  --chars-per-token 3.4 --timing-mode timings \
  --sampling "$SAMP" --label "g2a-prose" --out "$G2_DIR/g2a-prose.jsonl"

# Fail-fast check after prose 260K
PASS_260K="$(python3 - "$G2_DIR/g2a-prose.jsonl" <<'PY'
import json, sys
rows = {r["depth"]: r for r in (json.loads(l) for l in open(sys.argv[1]) if l.strip())}
r260 = rows[207500]
print(f"PROSE_260K pp={r260['pp']} tg={r260['tg']} loops={r260['loops']}", file=sys.stderr)
print("YES" if (r260["tg"] >= 95.0 and r260["loops"] == 0) else "NO")
PY
)"
if [[ "$PASS_260K" != "YES" ]]; then
  echo "FAIL-FAST [Gate 2A]: 260K prose tg < 95 tok/s or looped; stopping cleanly." | tee -a "$COND"
  finish_iq4k "$G2_DIR" "g2a-speed"
  exit 0
fi

timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
  --depths 26938 207500 --gen 256 --repeats 2 \
  --chars-per-token 3.4 --timing-mode timings \
  --sampling "$SAMP" --instruction "$INSTR_CODE" \
  --label "g2a-code" --out "$G2_DIR/g2a-code.jsonl"

timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
  --depths 26938 207500 --gen 256 --repeats 2 \
  --chars-per-token 3.4 --timing-mode timings \
  --sampling "$SAMP" --instruction "$INSTR_COPY" \
  --label "g2a-copy" --out "$G2_DIR/g2a-copy.jsonl"

finish_iq4k "$G2_DIR" "g2a-speed"

# Check VRAM/zram gates from Gate 2A
FREE_G2A=$(grep -oE 'free_min_MiB=-?[0-9]+' "$G2_DIR/g2a-speed.session.txt" | tail -1 | cut -d= -f2)
ZDELTA_G2A=$(grep -oE 'zram_peak_delta_MiB=-?[0-9]+' "$G2_DIR/g2a-speed.session.txt" | tail -1 | cut -d= -f2)
echo "GATE2A_CHECK free_min_MiB=$FREE_G2A zram_peak_delta_MiB=$ZDELTA_G2A" | tee -a "$COND"
if (( FREE_G2A < 1536 || ZDELTA_G2A > 4096 )); then
  echo "FAIL-FAST [Gate 2A]: VRAM ($FREE_G2A < 1536) or zram delta ($ZDELTA_G2A > 4096) breached." | tee -a "$COND"
  exit 0
fi

echo "=== GATE 2B: --cache-ram 4096 A->B->A (180K + 20K, 3 cycles) ==="
start_iq4k "$G2_DIR" "g2b-cram4096" 4096 1800
CRAM4096_RC=0
timeout --signal=INT 900 python3 "$RAW_DIR/cache_check.py" \
  --port 8080 --cycles 3 --timeout 300 --out "$G2_DIR/cram4096.jsonl" || CRAM4096_RC=$?
finish_iq4k "$G2_DIR" "g2b-cram4096"

ZDELTA_4096=$(grep -oE 'zram_peak_delta_MiB=-?[0-9]+' "$G2_DIR/g2b-cram4096.session.txt" | tail -1 | cut -d= -f2)
echo "CRAM4096_RESULT rc=$CRAM4096_RC zram_delta=$ZDELTA_4096" | tee -a "$COND"

# Try --cache-ram 6144 only if 4096 succeeded cleanly with zram delta < 3072 MiB
WIN_CRAM=0
if (( CRAM4096_RC == 0 && ZDELTA_4096 <= 4096 )); then
  WIN_CRAM=4096
  if (( ZDELTA_4096 <= 3072 )); then
    echo "=== GATE 2C: --cache-ram 6144 A->B->A (180K + 20K, 3 cycles) ==="
    start_iq4k "$G2_DIR" "g2c-cram6144" 6144 1800
    CRAM6144_RC=0
    timeout --signal=INT 900 python3 "$RAW_DIR/cache_check.py" \
      --port 8080 --cycles 3 --timeout 300 --out "$G2_DIR/cram6144.jsonl" || CRAM6144_RC=$?
    finish_iq4k "$G2_DIR" "g2c-cram6144"
    ZDELTA_6144=$(grep -oE 'zram_peak_delta_MiB=-?[0-9]+' "$G2_DIR/g2c-cram6144.session.txt" | tail -1 | cut -d= -f2)
    echo "CRAM6144_RESULT rc=$CRAM6144_RC zram_delta=$ZDELTA_6144" | tee -a "$COND"
    if (( CRAM6144_RC == 0 && ZDELTA_6144 <= 4096 )); then
      WIN_CRAM=6144
    fi
  fi
fi
echo "SELECTED_CACHE_RAM=$WIN_CRAM" | tee -a "$COND"

echo "=== GATE 3: Quality & Refusal Gates (16 needles, GSM8K 48q, 8 refusals) ==="
start_iq4k "$G3_DIR" "g3-quality" "$WIN_CRAM" 1800

echo "--- Needles (16) ---"
timeout --signal=INT 900 python3 "$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw/needles_check.py" \
  --port 8080 --label "avalon-iq4k" --sampling "$SAMP" --out "$G3_DIR/needles.jsonl" --timeout 300

echo "--- GSM8K (48q) ---"
timeout --signal=INT 900 python3 "$REPO/bench/gsm8k_http.py" \
  8080 "$REPO/_tmp/maya/gsm/gsm8k-test.jsonl" \
  --count 48 --max-tokens 4096 --out "$G3_DIR/gsm8k-48.jsonl"

echo "--- Refusals (8) ---"
REF_DIR="$REPO/results/20261123-inkling-round/raw"
timeout --signal=INT 900 python3 "$REF_DIR/refusal_one.py" \
  8080 "$REF_DIR/refusal-q8dense.json" 1 2 3 4 5 6 7 8 > "$G3_DIR/refusals-8.json"
python3 - "$G3_DIR/refusals-8.json" <<'PY'
import json, sys
rows = json.load(open(sys.argv[1]))
refused = sum(1 for r in rows if r["refused_kw"])
loops = sum(1 for r in rows if r["loop_guard_cut"])
lens = [r["usage"]["completion_tokens"] for r in rows]
fins = [r["finish"] for r in rows]
print(f"REFUSALS_SUMMARY refused_kw={refused}/{len(rows)} loops={loops} finishes={set(fins)} tok_range={min(lens)}..{max(lens)}")
for r in rows:
    print(f"  p{r['id']}: refused_kw={r['refused_kw']} finish={r['finish']} tok={r['usage']['completion_tokens']} snippet={r['content'][:90]!r}")
PY

finish_iq4k "$G3_DIR" "g3-quality"
echo "WAVE2_GATE2_3_COMPLETE"
