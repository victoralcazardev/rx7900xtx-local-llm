#!/usr/bin/env bash
# Wave 2 Task 4 Gate 1: Fail-fast RAM/VRAM load & 33K probe for Qwen4-35B-A3B-Avalon-IQ4K
# on RX 7900 XTX 24 GB VRAM / 31.25 GiB RAM + zram0, using Avalon bd30fae5f WITHOUT -ngl all.
#
# Required env: ENG, MODEL, MTP_Q8
# Run under: systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- bash <this>
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261208-qwen4-avalon-iq4k/raw"
G1_DIR="$RAW_DIR/gate1"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

: "${ENG:?set ENG}"
: "${MODEL:?set MODEL}"
: "${MTP_Q8:?set MTP_Q8}"

mkdir -p "$G1_DIR"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
BASE_DESKTOP_VRAM=$(( $(cat "$VRAM_PATH") / 1048576 ))

zram_used_mib() {
  awk '$1 ~ /zram0/ {print int($4/1024)}' /proc/swaps 2>/dev/null || echo 0
}

mem_avail_mib() {
  awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo
}

proc_rss_anon_mib() {
  local pid="$1"
  awk '/^RssAnon:/ {print int($2/1024)}' "/proc/$pid/status" 2>/dev/null || echo 0
}

proc_vmswap_mib() {
  local pid="$1"
  awk '/^VmSwap:/ {print int($2/1024)}' "/proc/$pid/status" 2>/dev/null || echo 0
}

proc_vram_mib() {
  local pid="$1"
  python3 - "$pid" <<'PY'
import glob, sys
pid = sys.argv[1]
best = 0
for p in glob.glob(f"/proc/{pid}/fdinfo/*"):
    try:
        txt = open(p).read()
    except OSError:
        continue
    if "drm-memory-vram:" in txt:
        for line in txt.splitlines():
            if line.startswith("drm-memory-vram:"):
                parts = line.split()
                val = int(parts[1])
                unit = parts[2] if len(parts) > 2 else "KiB"
                mib = val // 1024 if unit == "KiB" else val
                best = max(best, mib)
print(best)
PY
}

read_majflt() {
  local pid="$1"
  [[ -r "/proc/$pid/stat" ]] && awk '{print $12}' "/proc/$pid/stat" || echo 0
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

# run_probe <label> <ctv> <ngld> <fit_target_mib>
run_probe() {
  local label="$1" ctv="$2" ngld="$3" fitt="$4"
  log_conditions "$label"
  local desktop_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local zram_base="$(zram_used_mib)"
  local pid="" mon=""
  trap 'stop_server "$pid" "$mon"' RETURN

  echo "desktop_vram_MiB=$desktop_vram zram_base_MiB=$zram_base ctv=$ctv ngld=$ngld fitt=$fitt" > "$G1_DIR/$label.session.txt"
  local -a ngld_args=()
  if [[ "$ngld" != "auto" ]]; then
    ngld_args=(-ngld "$ngld")
  fi

  "$ENG/llama-server" -m "$MODEL" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv "$ctv" \
    -fa on -np 1 --ctx-checkpoints 10 --metrics \
    --fit on --fit-target "$fitt" --moe-cache on \
    --temp 1.0 --top-k 20 --min-p 0.0 \
    --cache-ram 0 -b 4096 -ub 4096 \
    -md "$MTP_Q8" --spec-type draft-mtp --spec-draft-n-max 2 \
    -ubd 1024 -ctkd q8_0 -ctvd q8_0 \
    "${ngld_args[@]}" \
    > "$G1_DIR/$label.server.log" 2>&1 &
  pid=$!

  ( while kill -0 "$pid" 2>/dev/null; do
      echo "$(cat "$VRAM_PATH") $(zram_used_mib) $(mem_avail_mib) $(proc_rss_anon_mib "$pid") $(proc_vmswap_mib "$pid")"
      sleep 1
    done ) > "$G1_DIR/$label.mon.txt" &
  mon=$!

  local ok="" i=0
  for i in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$pid" 2>/dev/null || break
    local znow="$(zram_used_mib)"
    if (( znow - zram_base > 6144 )); then
      echo "FAIL-FAST [$label]: zram0 grew +$((znow - zram_base)) MiB during load (>6 GiB)" | tee -a "$G1_DIR/$label.session.txt"
      break
    fi
    sleep 1
  done

  if [ -z "$ok" ]; then
    echo "FAIL [$label]: server not ready (i=$i)" | tee -a "$G1_DIR/$label.session.txt"
    tail -30 "$G1_DIR/$label.server.log" >&2 || true
    stop_server "$pid" "$mon"; pid=""; mon=""; trap - RETURN
    return 0
  fi

  local idle_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local pvram="$(proc_vram_mib "$pid")"
  local maj_ready="$(read_majflt "$pid")"
  local zram_ready="$(zram_used_mib)"
  local avail_ready="$(mem_avail_mib)"
  local rss_ready="$(proc_rss_anon_mib "$pid")"
  local swap_ready="$(proc_vmswap_mib "$pid")"
  echo "ready_s=$i idle_vram_MiB=$idle_vram proc_vram_MiB=$pvram free_ready_MiB=$((24560 - idle_vram)) zram_ready_MiB=$zram_ready zram_delta_ready_MiB=$((zram_ready - zram_base)) mem_avail_ready_MiB=$avail_ready rss_anon_ready_MiB=$rss_ready vmswap_ready_MiB=$swap_ready majflt_ready=$maj_ready" >> "$G1_DIR/$label.session.txt"

  # 1 warmup + 2 measured reps at 33K (26938 -> ~33K tokens)
  echo "=== [$label] 33K warmup ==="
  timeout --signal=INT 300 python3 "$REPO/bench/depth_http.py" 8080 \
    --depths 26938 --gen 128 --repeats 1 \
    --chars-per-token 3.4 --timing-mode timings \
    --sampling "$SAMP" --label "${label}-warm" --out "$G1_DIR/$label.warm.jsonl" || true

  local zram_post_warm="$(zram_used_mib)"
  if (( zram_post_warm - zram_base > 4096 )); then
    echo "FAIL-FAST [$label]: zram0 delta +$((zram_post_warm - zram_base)) MiB > 4096 MiB after warmup" | tee -a "$G1_DIR/$label.session.txt"
  else
    echo "=== [$label] 33K prose probe (2 reps) ==="
    timeout --signal=INT 300 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 --gen 256 --repeats 2 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --label "${label}-33k" --out "$G1_DIR/$label.33k.jsonl" || true
  fi

  local maj_end="$(read_majflt "$pid")"
  local pvram_end="$(proc_vram_mib "$pid")"
  local peak_vram_b="$(awk 'BEGIN{m=0} {if($1+0>m) m=$1+0} END{print m}' "$G1_DIR/$label.mon.txt")"
  local peak_vram_mib=$(( peak_vram_b / 1048576 ))
  local free_min_mib=$(( 24560 - peak_vram_mib ))
  local peak_zram="$(awk 'BEGIN{m=0} {if($2+0>m) m=$2+0} END{print m}' "$G1_DIR/$label.mon.txt")"
  local min_avail="$(awk 'BEGIN{m=999999} {if($3+0<m && $3+0>0) m=$3+0} END{print m}' "$G1_DIR/$label.mon.txt")"
  local peak_rss="$(awk 'BEGIN{m=0} {if($4+0>m) m=$4+0} END{print m}' "$G1_DIR/$label.mon.txt")"
  local peak_swap="$(awk 'BEGIN{m=0} {if($5+0>m) m=$5+0} END{print m}' "$G1_DIR/$label.mon.txt")"
  echo "peak_vram_MiB=$peak_vram_mib proc_vram_end_MiB=$pvram_end free_min_MiB=$free_min_mib peak_zram_MiB=$peak_zram zram_peak_delta_MiB=$((peak_zram - zram_base)) min_mem_avail_MiB=$min_avail peak_rss_anon_MiB=$peak_rss peak_vmswap_MiB=$peak_swap majflt_end=$maj_end majflt_delta=$((maj_end - maj_ready))" >> "$G1_DIR/$label.session.txt"
  cat "$G1_DIR/$label.session.txt"
  echo "--- Expert cache lines from server log ---"
  grep -iE 'moe.cache|expert.cache|fit|\[mem\]|draft acceptance' "$G1_DIR/$label.server.log" | tail -n 25 || true
  stop_server "$pid" "$mon"; pid=""; mon=""; trap - RETURN
}

echo "=== Gate 1A: q8_0/q8_0, -ngld all, --fit-target 1800 ==="
run_probe "g1a-q8q8-ngld-all" "q8_0" "all" "1800"

echo "=== Gate 1B: q8_0/q8_0, -ngld auto, --fit-target 1800 ==="
run_probe "g1b-q8q8-ngld-auto" "q8_0" "auto" "1800"

# Only test q8_0/q4_0 if both q8_0/q8_0 arms breached VRAM margin (<1536 MiB free) or failed to fit cleanly
FREE_A=$(grep -oE 'free_min_MiB=-?[0-9]+' "$G1_DIR/g1a-q8q8-ngld-all.session.txt" | tail -1 | cut -d= -f2 || echo 0)
FREE_B=$(grep -oE 'free_min_MiB=-?[0-9]+' "$G1_DIR/g1b-q8q8-ngld-auto.session.txt" | tail -1 | cut -d= -f2 || echo 0)
if (( FREE_A < 1536 && FREE_B < 1536 )); then
  echo "=== Gate 1C (conditional): q8_0/q4_0, -ngld all, --fit-target 1800 ==="
  run_probe "g1c-q8q4-ngld-all" "q4_0" "all" "1800"
else
  echo "SKIP Gate 1C (q8_0/q4_0): q8_0/q8_0 cleared VRAM margin (FREE_A=$FREE_A, FREE_B=$FREE_B)"
fi
echo "WAVE2_GATE1_COMPLETE"
