#!/bin/bash
# usage: stage.sh <label> <model.gguf> <outdir> <phases> [server args...]
#   phases: comma list of speed,needles,gsm,refusal (in that order when present)
# Env: ENGINE (required), INSTR (depth_http --instruction), REPO (default: the git checkout holding this script), DEPTHS, REPS, GSM_N.
# Keeps the first nonzero phase status, kills the server on any exit, one server on 127.0.0.1:8080.
set -u
label=$1; model=$2; out=$3; phases=$4; shift 4
phases=${phases// /}
REPO=${REPO:-$(git -C "$(dirname "$0")" rev-parse --show-toplevel)}
RAW="$REPO"/results/20261206-qwen4-engine-screen/raw
ENGINE=${ENGINE:?set ENGINE to the Avalon build folder}
DEPTHS=${DEPTHS:-"26938 209951"}   # 33K / 259K prompt tokens (stage-1 calibration, chars-per-token 3.4)
REPS=${REPS:-2}; GSM_N=${GSM_N:-48}
SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
VRAM=/sys/class/drm/card1/device/mem_info_vram_used
for ph in ${phases//,/ }; do case $ph in speed|needles|gsm|refusal) ;; *) echo "unknown phase: $ph"; exit 2;; esac; done
[ -z "${phases//,/}" ] && { echo "no phases"; exit 2; }
mkdir -p "$out"
pgrep -x llama-server >/dev/null && { echo "a llama-server is already running"; exit 3; }
# Another GPU user (a VAAPI video job) skews every number: wait for it, and flag the arm if it shows up mid-run.
busy() { pgrep -f 'ffmpeg.*vaapi|harness\.replay' >/dev/null; }
while busy; do sleep 30; done
pid=""; mon=""
cleanup() { [ -n "$mon" ] && kill "$mon" 2>/dev/null; [ -n "$pid" ] && { kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; }; }
trap cleanup EXIT
echo "desktop_vram_MiB=$(( $(cat $VRAM)/1048576 ))" > "$out/$label.session.txt"
echo "args: $*" >> "$out/$label.session.txt"
"$ENGINE/llama-server" -m "$model" --host 127.0.0.1 --port 8080 "$@" > "$out/$label.server.log" 2>&1 &
pid=$!
( while kill -0 $pid 2>/dev/null; do cat $VRAM; busy && echo contended >&2; sleep 1; done ) > "$out/$label.vram.txt" 2> "$out/$label.contended.txt" &
mon=$!
ok=""
for i in $(seq 1 600); do
  curl -sf http://127.0.0.1:8080/health >/dev/null && { ok=1; break; }
  kill -0 $pid 2>/dev/null || break
  sleep 1
done
[ -z "$ok" ] && { echo "server not ready"; tail -20 "$out/$label.server.log"; exit 4; }
echo "ready_s=$i idle_vram_MiB=$(( $(cat $VRAM)/1048576 ))" >> "$out/$label.session.txt"
rc=0
run() { "$@"; local r=$?; [ $r -ne 0 ] && [ $rc -eq 0 ] && rc=$r; echo "$(date +%T) phase rc=$r: ${*:1:3}" >> "$out/$label.session.txt"; }
case ",$phases," in *,speed,*)
  run python3 "$REPO"/bench/depth_http.py 8080 --depths $DEPTHS --gen 256 --repeats $REPS --sampling "$SAMP" \
    --chars-per-token 3.4 ${INSTR:+--instruction "$INSTR"} --label "$label" --timing-mode timings --out "$out/$label.speed.jsonl" ;; esac
case ",$phases," in *,needles,*)
  run python3 "$RAW"/coherence.py --port 8080 --label "$label" --sampling "$SAMP" --out "$out/$label.needles.jsonl" ;; esac
case ",$phases," in *,gsm,*)
  run python3 "$REPO"/bench/gsm8k_http.py 8080 "$REPO"/_tmp/maya/gsm/gsm8k-test.jsonl --count $GSM_N \
    --max-tokens 4096 --out "$out/$label.gsm.jsonl" ;; esac
case ",$phases," in *,refusal,*)
  ref="$REPO"/results/20261123-inkling-round/raw
  run sh -c 'python3 "$1"/refusal_one.py 8080 "$1"/refusal-q8dense.json 1 2 3 4 5 6 7 8 > "$2"' _ "$ref" "$out/$label.refusal.json" ;; esac
peak=$(sort -n "$out/$label.vram.txt" | tail -1)
echo "peak_vram_MiB=$(( peak/1048576 )) free_MiB=$(( 24560 - peak/1048576 )) contended_s=$(wc -l < "$out/$label.contended.txt") rc=$rc" >> "$out/$label.session.txt"
cat "$out/$label.session.txt"
exit $rc
