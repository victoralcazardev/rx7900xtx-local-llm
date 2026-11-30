#!/usr/bin/env bash
# Run arms one at a time, each only once the host is idle (no ffmpeg/VAAPI render for 90 s and 1-min load < 4):
# the user's renders share the GPU. An arm still not idle after GATE_S seconds (default 1200) is skipped and logged.
# Stops the production server first and relaunches it (scripts/launch.py --background) at the end.
# usage: queue-gated.sh <arm>...
set -u
R=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$R/../../.." && pwd)
GATE_S=${GATE_S:-1200}
wait_idle() {
  local end=$((SECONDS+GATE_S)) idle=0 l
  while [ $SECONDS -lt $end ]; do
    l=$(cut -d' ' -f1 /proc/loadavg)
    if ! pgrep -x ffmpeg >/dev/null && awk "BEGIN{exit !($l<4)}"; then idle=$((idle+15)); else idle=0; fi
    [ $idle -ge 90 ] && return 0
    sleep 15
  done
  return 1
}
python3 "$REPO/scripts/launch.py" --stop
for arm in "$@"; do
  if ! wait_idle; then echo "$(date +%T) !!! $arm skipped: host not idle for ${GATE_S}s"; echo "$(date -Is) $arm skipped (not idle)" >> "$R/conditions.txt"; continue; fi
  echo "$(date +%T) >>> $arm"
  "$R/run.sh" "$arm" || echo "$(date +%T) !!! $arm failed rc=$?"
done
python3 "$REPO/scripts/launch.py" --background > "$REPO/_tmp/relaunch-after-queue-gated.txt" 2>&1
echo "$(date +%T) QUEUE-GATED-DONE"
