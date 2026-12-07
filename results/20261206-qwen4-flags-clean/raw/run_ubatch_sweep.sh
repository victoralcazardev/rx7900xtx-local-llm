#!/usr/bin/env bash
# Step 4: Clean -ub / -b sweep on idle host using results/20261206-qwen4-kv/raw/stage.sh.
# Discards 1 warm-up arm, then runs balanced order:
#   512 -> 1024 -> 2048 -> 4096 -> 4096 -> 2048 -> 1024 -> 512
# (-b 2048 for 512/1024/2048; -b 4096 for 4096; skips 4096-p2 if free VRAM < 2500 MiB).
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
STAGE="$REPO/results/20261206-qwen4-kv/raw/stage.sh"
ENGINE="${ENGINE:?set ENGINE to the Avalon build folder}"
MODEL="${MODEL:?set MODEL to the Qwen4 GGUF shard 1 path}"
OUT="$REPO/results/20261206-qwen4-flags-clean/raw/ubatch"
COND="$REPO/results/20261206-qwen4-flags-clean/raw/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

mkdir -p "$OUT"
export ENGINE
export LD_LIBRARY_PATH="${ENGINE}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

BASE_VRAM=$(( $(cat "$VRAM_PATH") / 1048576 ))

log_and_guard() {
  local tag="$1"
  local procs cap vram
  procs="$(pgrep -a -x 'llama-server|nib|maya-ik2|ffmpeg' || true)"
  cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
  vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  {
    echo "=== $(date -Iseconds) step4-$tag ==="
    echo "pgrep: ${procs:-NONE}"
    echo "power1_cap: $cap"
    echo "desktop_vram_MiB: $vram (baseline $BASE_VRAM)"
    free -h
  } >> "$COND"
  if pgrep -x ffmpeg >/dev/null; then
    echo "ABORT: ffmpeg is running before $tag" >&2
    exit 10
  fi
  if [[ "$cap" != "272000000" ]]; then
    echo "ABORT: power1_cap=$cap != 272000000 before $tag" >&2
    exit 11
  fi
  if (( vram - BASE_VRAM > 500 )); then
    echo "ABORT: desktop VRAM jumped >500 MiB ($BASE_VRAM -> $vram) before $tag" >&2
    exit 12
  fi
}

COMMON=(-c 262144 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics
        -ctk q8_0 -ctv q8_0
        --spec-type draft-mtp --spec-draft-n-max 2
        --temp 1.0 --top-k 20 --min-p 0.0
        --cache-ram 6144)

# 1. Warm-up arm (discarded, 33K x 1 rep)
log_and_guard "warmup"
DEPTHS="26938" REPS=1 bash "$STAGE" "warmup" "$MODEL" "$OUT" speed "${COMMON[@]}" -b 2048 -ub 512

# 2. Balanced sweep
ARMS=(
  "ub512-p1:2048:512"
  "ub1024-p1:2048:1024"
  "ub2048-p1:2048:2048"
  "ub4096-p1:4096:4096"
  "ub4096-p2:4096:4096"
  "ub2048-p2:2048:2048"
  "ub1024-p2:2048:1024"
  "ub512-p2:2048:512"
)

skip_4096_p2=0
for spec in "${ARMS[@]}"; do
  IFS=: read -r label b ub <<< "$spec"
  if [[ "$label" == "ub4096-p2" && "$skip_4096_p2" -eq 1 ]]; then
    echo "Skipping $label (ub4096-p1 free VRAM < 2500 MiB)" | tee -a "$COND"
    continue
  fi
  log_and_guard "$label"
  DEPTHS="26938 209951" REPS=2 bash "$STAGE" "$label" "$MODEL" "$OUT" speed "${COMMON[@]}" -b "$b" -ub "$ub"
  if [[ "$label" == "ub4096-p1" ]]; then
    free_mib=$(sed -n 's/.*free_MiB=\([0-9]*\).*/\1/p' "$OUT/$label.session.txt" | tail -1)
    echo "ub4096-p1 free_MiB=${free_mib:-unknown}"
    if [[ -n "$free_mib" && "$free_mib" -lt 2500 ]]; then
      skip_4096_p2=1
    fi
  fi
done
