#!/usr/bin/env bash
# Start reliability of a nib build on two HIP runtimes, alternated: CachyOS's packaged libamdhip64 (sys) and Arch's
# generic build (fix, docs/sop/install.md). One start = serve up to 240 s, one short request, stop. Each line of
# start-ab.txt: time, runtime, attempt, outcome (up / exit <code> / hang) and the last log line.
# usage: start-ab.sh <nib-dir> <rounds>
set -u
R=$(cd "$(dirname "$0")" && pwd)
L=~/IA/rx7900xtx-local-llm/_tmp/r1129
P=~/IA/Modelos/Inkling-2-Mini-Nib-Pack
FIX=~/IA/Motores/rocm-10.1-arch-hip/pkg/opt/rocm/lib
cd "$1" || exit 1
for i in $(seq 1 "$2"); do
  for rt in sys fix; do
    lib=/opt/rocm/lib; [ $rt = fix ] && lib=$FIX:/opt/rocm/lib
    env HIP_VISIBLE_DEVICES=0 LD_LIBRARY_PATH=$lib ./build/nib serve -m $P/Inkling-2-Mini-Unbound-v2.1-NVFP4-Mixed.gguf \
      --mtp $P/mtp.safetensors --no-vision --slots 1 -c 262144 --kv-type q8_0 --sparse-pages 224 \
      --host 127.0.0.1 --port 4444 > "$L/start-$rt-$i.log" 2>&1 &
    pid=$! out=hang
    for j in $(seq 1 120); do
      if curl -sf -m 30 127.0.0.1:4444/v1/chat/completions -H 'content-type: application/json' \
        -d '{"messages":[{"role":"user","content":"hi"}],"max_tokens":8,"reasoning_effort":"none"}' >/dev/null; then
        out=up; break
      fi
      kill -0 $pid 2>/dev/null || { wait $pid; out="exit $?"; break; }
      sleep 2
    done
    echo "$(date -Is) $rt $i $out | $(tail -n 1 "$L/start-$rt-$i.log" | cut -c1-120)" | tee -a "$R/start-ab.txt"
    kill -INT $pid 2>/dev/null; sleep 4; kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null; sleep 3
  done
done
