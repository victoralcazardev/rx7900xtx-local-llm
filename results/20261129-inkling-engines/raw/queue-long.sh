#!/usr/bin/env bash
# Queue Q7 step 2 (docs/ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29): context above 262K on nib PR #18
# (sparse cap 1M). Fit estimates (round README, L13): Unbound NVFP4-Mixed ~355K with q8_0 KV, ~600K with q4_1.
# One arm at a time: speed sweep to the top depth. Retrieval at the long depths is a separate quality run
# (NDEPTHS=... run.sh nibpr18 quality) once an arm is fast enough to be worth it.
set -u
R=$(cd "$(dirname "$0")" && pwd)
echo "$(date -Is) queue-long start ffmpeg=$(pgrep -c ffmpeg)" >> "$R/conditions.txt"
CTX=327680 KV=q8_0 TAG=q8-320k DEPTHS="131072 250000 315000" "$R/run.sh" nibpr18 || echo "!!! q8-320k rc=$?"
# 2026-11-29: this arm faulted the GPU and forced a full amdgpu reset (desktop apps lost their windows); opt-in only.
if [ "${ALLOW_524K:-0}" != 1 ]; then echo "skip q41-524k (set ALLOW_524K=1; it reset the GPU on 2026-11-29)"; else
CTX=524288 KV=q4_1 TAG=q41-524k DEPTHS="8192 131072 250000 380000 500000" "$R/run.sh" nibpr18 || echo "!!! q41-524k rc=$?"
fi
echo "$(date +%T) QUEUE-LONG-DONE"
