#!/bin/bash
# T1 engine screen: one llama-server session per arm (avalon, b13029, avalon drift).
# usage: run_arm.sh <label> <engine_dir> <outdir>
# env:
#   PHASES  space-separated subset of "probe calib sweep text coherence drift" (default "sweep text coherence")
#   DEPTHS  sweep target prompt_token depths (default "7800 33000 138000 259000")
#   REPS    depth_http.py --repeats (default 2)
#   CPT     --chars-per-token; required unless the calib phase runs first
#   GEN     --gen (default 256)
#   TEXT_DEPTHS  depths for the text-skim phase (default "138000 259000")
#   MODEL   GGUF path (default $HOME/models/Qwen4-35B-A3B-GSQ-RCO/...-00001-of-00002.gguf)
#   SAMP    --sampling JSON (default: card sampling + Avalon's enable_thinking workaround)
#   T1OUT   where probe/calibration/text-skim files go (default <outdir>)
# Runs one server on 127.0.0.1:8080, polls /health (never pipes a held server through tail),
# samples VRAM every second with phase markers, and stops the server at the end.
set -uo pipefail
label=${1:?label}; eng=${2:?engine_dir}; out=${3:?outdir}
T1=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$T1
while [ ! -f "$REPO/bench/depth_http.py" ] && [ "$REPO" != "/" ]; do REPO=$(dirname "$REPO"); done
[ -f "$REPO/bench/depth_http.py" ] || { echo "cannot find the repository root above $T1" >&2; exit 2; }
MODEL=${MODEL:-$HOME/models/Qwen4-35B-A3B-GSQ-RCO/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf}
DEPTHS=${DEPTHS:-"7800 33000 138000 259000"}
REPS=${REPS:-2}
GEN=${GEN:-256}
TEXT_DEPTHS=${TEXT_DEPTHS:-}
PHASES=${PHASES:-"sweep text coherence"}
CPT=${CPT:-}
T1OUT=${T1OUT:-$out}
SAMP=${SAMP:-'{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'}
VRAM=/sys/class/drm/card1/device/mem_info_vram_used
TOTAL=/sys/class/drm/card1/device/mem_info_vram_total

mkdir -p "$out" "$T1OUT"
pgrep -x llama-server >/dev/null && { echo "a llama-server is already running" >&2; exit 3; }
base=$(cat "$VRAM")

ARGS=(-m "$MODEL" --host 127.0.0.1 --port 8080 -c 262144 -fa on -np 1 -ngl all
      -ctk q8_0 -ctv q8_0 --spec-type draft-mtp --spec-draft-n-max 2
      --temp 1.0 --top-k 20 --min-p 0.0)
{
  echo "label=$label"
  echo "engine=$eng"
  echo "started=$(date -Is)"
  echo "baseline_vram_bytes=$base"
  echo "baseline_vram_MiB=$(( base / 1048576 ))"
  echo "card_total_bytes=$(cat "$TOTAL")"
  echo "cmd: \"$eng/llama-server\" ${ARGS[*]}"
} > "$out/$label.session.txt"

setsid "$eng/llama-server" "${ARGS[@]}" > "$out/$label.server.log" 2>&1 &
pid=$!
: > "$out/$label.vram.txt"
( while kill -0 "$pid" 2>/dev/null; do echo "$(date +%s) $(cat "$VRAM")"; sleep 1; done ) >> "$out/$label.vram.txt" &
mon=$!
trap 'kill "$mon" 2>/dev/null' EXIT

phase() { echo "phase $1 $(date +%s) $(cat "$VRAM")" >> "$out/$label.vram.txt"; }

ready=no
for i in $(seq 1 600); do
  curl -sf http://127.0.0.1:8080/health >/dev/null && { ready=yes; break; }
  kill -0 "$pid" 2>/dev/null || { echo "server died before /health" >&2; tail -40 "$out/$label.server.log" >&2; kill "$mon" 2>/dev/null; exit 4; }
  sleep 1
done
[ "$ready" = yes ] || { echo "no /health after 600 s" >&2; kill "$pid" "$mon" 2>/dev/null; exit 5; }
echo "$(date +%T) $label ready after ${i}s; vram $(( ($(cat "$VRAM") - base) / 1048576 )) MiB above desktop" | tee -a "$out/$label.session.txt"

rc=0
for p in $PHASES; do
  phase "begin-$p"
  case $p in
    probe)
      python3 "$T1/probe.py" --port 8080 --label "$label" --sampling "$SAMP" --out "$T1OUT/$label.probe.json"
      rc=$?
      ;;
    calib)
      python3 "$T1/calib.py" --port 8080 --targets $DEPTHS --cpt "${CPT:-3.4}" --out "$T1OUT/calibration.json"
      rc=$?
      if [ $rc -eq 0 ]; then
        DEPTHS=$(python3 -c "import json,sys;print(' '.join(str(d) for d in json.load(open(sys.argv[1]))['depths']))" "$T1OUT/calibration.json")
        echo "calibrated DEPTHS=$DEPTHS CPT=${CPT:-3.4}" | tee -a "$out/$label.session.txt"
      fi
      ;;
    sweep)
      python3 "$REPO/bench/depth_http.py" 8080 --depths $DEPTHS --gen "$GEN" --repeats "$REPS" \
        --timing-mode timings --sampling "$SAMP" --chars-per-token "${CPT:?CPT unset -- run the calib phase first}" \
        --label "$label" --out "$out/$label.speed.jsonl" > "$out/$label.depth.log" 2>&1
      rc=$?
      tail -4 "$out/$label.depth.log"
      ;;
    text)
      TD=${TEXT_DEPTHS:-$(echo $DEPTHS | awk '{print $(NF-1), $NF}')}
      python3 "$T1/textcheck.py" --port 8080 --depths $TD --gen "$GEN" --chars-per-token "${CPT:?CPT unset}" \
        --sampling "$SAMP" --label "$label" --out "$T1OUT/$label.text.jsonl" --full-dir "$T1OUT/full"
      rc=$?
      ;;
    coherence)
      python3 "$T1/coherence.py" --port 8080 --sampling "$SAMP" --label "$label" --out "$out/$label.needles.jsonl"
      rc=$?
      ;;
    drift)
      D33=$(echo $DEPTHS | awk '{print $2}')
      python3 "$REPO/bench/depth_http.py" 8080 --depths "$D33" --gen "$GEN" --repeats 1 \
        --timing-mode timings --sampling "$SAMP" --chars-per-token "${CPT:?CPT unset}" \
        --label "$label-drift" --out "$out/$label.drift.jsonl" > "$out/$label.drift.log" 2>&1
      rc=$?
      cat "$out/$label.drift.log"
      ;;
    *)
      echo "unknown phase $p" >&2; rc=2 ;;
  esac
  phase "end-$p"
  echo "phase $p rc=$rc at $(date -Is)" | tee -a "$out/$label.session.txt"
done

kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; kill "$mon" 2>/dev/null
echo "stopped=$(date -Is)" >> "$out/$label.session.txt"
python3 "$T1/vram.py" "$out/$label.vram.txt" | tee -a "$out/$label.session.txt"
exit $rc
