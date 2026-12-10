#!/usr/bin/env bash
# Task 4: growing single-slot MTP session 80K->140K on Avalon main via the production profile.
# Required env: MANIFEST (local manifest whose [engines] avalon points at the engine under test)
# Run under: systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- bash <this>
set -euo pipefail
REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW="$REPO/results/20261210-qwen4-avalon-main-b7/raw"
: "${MANIFEST:?set MANIFEST}"
cd "$REPO"
[[ "$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)" == 272000000 ]] || { echo "ABORT: power cap"; exit 11; }
! pgrep -x ffmpeg >/dev/null || { echo "ABORT: ffmpeg"; exit 10; }
export LOCAL_MANIFEST="$MANIFEST"
python3 scripts/launch.py qwen4-sc117-avalon --background --wait
rc=0
python3 "$RAW/grow_session.py" --port 8080 --start 80000 --end 140000 --step 8000 --stall-s 120 \
  --out "$RAW/grow_session.jsonl" || rc=$?
pid="$(pgrep -x llama-server || true)"
[[ -n "$pid" ]] && echo "majflt_end=$(awk '{print $12}' /proc/$pid/stat)" >> "$RAW/grow_session.txt"
cp "$(ls -t _tmp/logs/*.log | head -1)" "$RAW/grow_session.server.log"
python3 scripts/launch.py --stop  # stall watchdog: the server never outlives a failed run
echo "grow_rc=$rc" >> "$RAW/grow_session.txt"
exit $rc
