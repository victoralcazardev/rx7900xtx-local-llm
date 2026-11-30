#!/usr/bin/env bash
# One engine arm of the 2026-11-29 Inkling round: start the server on :4444, wait, run the depth sweep
# (7.8K/33K/134K/258K, 256 tokens, median of 2) and optionally GSM8K, stop it. Same corpus, prompts and
# production sampling (Unbound card, temp 0.6 / top_p 0.95, plus top_k 256) for every arm.
# mode speed (default): the depth sweep; quality: GSM8K 192 greedy (nib arms through --raw, since Nib's chat template
# primes the text channel; results/20261124-nib-trial) and multi-needle retrieval at ~32K/~128K/~245K prompt tokens.
# usage: [CTX=<tokens>] [KV=q8_0|q4_1] [DEPTHS="<tokens>..."] [NDEPTHS="<tokens>..."] [TAG=<suffix>] run.sh <arm> [speed|quality]
# (nib arms only for CTX/KV; TAG is appended to the label and the output names)
set -u
arm=$1 mode=${2:-speed} lab=$1${TAG:+-$TAG}
R=$(cd "$(dirname "$0")" && pwd)
L=~/IA/rx7900xtx-local-llm/_tmp/r1129
S=~/IA/Motores/src
M=~/IA/Modelos
CRASH_LOG=$R/startup-crashes.txt
source "$R/serve-lib.sh"
samp='{"temperature":0.6,"top_p":0.95,"top_k":256,"min_p":0.0}'
UNB=$M/Inkling-2-Mini-Nib-Pack/Inkling-2-Mini-Unbound-v2.1-NVFP4-Mixed.gguf
DSPARK=$M/Inkling-2-Mini-Nib-Pack/mtp.safetensors
V31=$M/Inkling-2-Mini-Unbound-v3.1-GSQ-RCO-Abiray/Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO-IQ3_S.gguf
V31G=$M/Inkling-2-Mini-Nib-Pack/Inkling-2-Mini-Unbound-v3.1-attn-NVFP4-Mixed.gguf
# one line: a newline here ended the exec line inside bash -c and dropped the rest (fixed 2026-11-29 22:30)
nibargs="--no-vision --slots 1 -c ${CTX:-262144} --kv-type ${KV:-q8_0} --sparse-pages 224 --default-temp 0.6 --default-top-p 0.95 --default-top-k 256 --default-min-p 0.0 --host 127.0.0.1 --port 4444"
maya() {  # <checkout> <config.json>: serve/server.py of a maya-family checkout
  echo "cd $1 && exec .venv/bin/python serve/server.py --engine maya --config $2 --tokenizer ik2/tokenizer --host 127.0.0.1 --port 4444"
}
case $arm in
  nib-prod)     cmd="cd $S/nib-thinkcap && exec ./build/nib serve -m $UNB --mtp $DSPARK $nibargs" ;;
  nibmain)      cmd="cd $S/nib-9c32475 && exec ./build/nib serve -m $UNB --mtp $DSPARK $nibargs" ;;  # main 9c32475 (PR #16 deadlock fix) + thinking-cap patch
  nibmain-sd)   cmd="cd $S/nib-9c32475 && exec ./build/nib serve -m $UNB --mtp $M/Inkling-2-Mini-DSpark-selfdistill-archmag3/mtp.safetensors $nibargs" ;;  # queue Q6c: archmag3 self-distilled DSpark (rev 016bfa29, sha256 426bfcfa…)
  nibmain-base) cmd="cd $S/nib-9c32475 && exec ./build/nib serve -m $M/Inkling-2-Mini-Nib-Pack/Inkling-2-Mini-NVFP4-Mixed.gguf --mtp $DSPARK $nibargs" ;;  # base Nib-Pack (no Unbound graft), same sampling as every arm
  nib80-base)   cmd="cd $S/nib-80d96d0 && exec ./build/nib serve -m $M/Inkling-2-Mini-Nib-Pack/Inkling-2-Mini-NVFP4-Mixed.gguf --mtp $DSPARK $nibargs" ;;  # main 80d96d0 (RDNA3 prefill phases 1-3c) + thinking-cap patch, base Nib-Pack
  nib80-base-ub1k) cmd="cd $S/nib-80d96d0 && exec ./build/nib serve -m $M/Inkling-2-Mini-Nib-Pack/Inkling-2-Mini-NVFP4-Mixed.gguf --mtp $DSPARK --ubatch 1024 $nibargs" ;;  # 80d96d0 opt-in ubatch 1024 (Phase 2/3c prefill)
  nib80-v31)    cmd="cd $S/nib-80d96d0 && exec ./build/nib serve -m $V31 --mtp $DSPARK --ubatch 1024 $nibargs" ;;  # Abiray Unbound v3.1 GSQ-RCO IQ3_S as published (2026-11-30)
  nib80-v31g)   cmd="cd $S/nib-80d96d0 && exec ./build/nib serve -m $V31G --mtp $DSPARK --ubatch 1024 $nibargs" ;;  # Nib-Pack + v3.1 attention grafted from the Abiray file
  nib80-prod)   cmd="cd $S/nib-80d96d0 && exec ./build/nib serve -m $UNB --mtp $DSPARK --ubatch 1024 $nibargs" ;;  # production file (v2.1 graft) on the same build
  nibpr18-v31)  cmd="cd $S/nib-pr18 && exec ./build/nib serve -m $V31 --mtp $DSPARK $nibargs" ;;  # PR #18 (sparse cap 1M) with the Abiray v3.1 file; user ceiling 327,680
  nibpr18)      cmd="cd $S/nib-pr18 && exec ./build/nib serve -m $UNB --mtp $DSPARK $nibargs" ;;  # nib PR #18 ac6a9b98 (sparse cap 1M), unpatched
  nib040)       cmd="cd $S/nib-v040 && exec ./build/nib serve -m $UNB --mtp $DSPARK $nibargs" ;;
  nib040-df2)   cmd="cd $S/nib-v040 && exec ./build/nib serve -m $UNB --mtp $M/Inkling-2-Mini-DFlash2 $nibargs" ;;
  nib040-ub1k)  cmd="cd $S/nib-v040 && exec ./build/nib serve -m $UNB --mtp $DSPARK --ubatch 1024 $nibargs" ;;
  nib040-dense) cmd="cd $S/nib-v040 && exec ./build/nib serve -m $UNB --mtp $DSPARK ${nibargs/--sparse-pages 224/--sparse-pages 0}" ;;
  # the committed configs carry redacted `~/` paths; serve/server.py does not expand them, so run an expanded copy
  pmaya86-*)    sed "s#~/#$HOME/#g" "$R/$arm.json" > "$L/$arm.json"; cmd=$(maya $S/project-maya-v1.1.86 "$L/$arm.json") ;;  # v1.1.86 reads llama.cpp-master inkling2_loop GGUFs (#1332)
  pmaya-*)      sed "s#~/#$HOME/#g" "$R/$arm.json" > "$L/$arm.json"; cmd=$(maya $S/project-maya-v1.1.85 "$L/$arm.json") ;;
  tintero-*)    sed "s#~/#$HOME/#g" "$R/$arm.json" > "$L/$arm.json"; cmd=$(maya $S/tintero-v021 "$L/$arm.json") ;;
  *) echo "unknown arm $arm"; exit 2 ;;
esac
# a server left on the port would answer for this arm (happened once: a Maya arm measured the previous nib)
if ss -ltn | grep -q ':4444 '; then echo "port 4444 busy before $arm"; exit 3; fi
echo "$(date -Is) $arm start load $(cut -d' ' -f1-3 /proc/loadavg)" >> "$R/conditions.txt"
# Every arm runs on Arch's generic HIP runtime (local.toml [build] hip_runtime_lib; docs/sop/install.md: CachyOS's
# x86-64-v3 libamdhip64 segfaults at random in hipStreamCreate). HIPLIB= (empty) keeps the system runtime.
HIPLIB=${HIPLIB-$HOME/IA/Motores/rocm-10.1-arch-hip/pkg/opt/rocm/lib}
start_nib "$arm" "$L/serve-$arm.log" env HIP_VISIBLE_DEVICES=0 ROCBLAS_TENSILE_LIBPATH=/opt/rocm/lib/rocblas/library \
  LD_LIBRARY_PATH="${HIPLIB:+$HIPLIB:}/opt/rocm/lib" \
  bash -c "$cmd" || { echo "$arm never came up; see $L/serve-$arm.log"; exit 1; }
# warm-up: the first request after a start pays one-time costs (Project Maya: 4 tok/s on a 27-token prompt)
python3 "$R/depth_http.py" 4444 --depths 2048 --gen 64 --repeats 1 --sampling "$samp" --label "$arm-warmup" >/dev/null
G=~/IA/rx7900xtx-local-llm/_tmp/maya/gsm/gsm8k-test.jsonl
rc=0
if [ "$mode" = speed ]; then
  python3 "$R/depth_http.py" 4444 --depths ${DEPTHS:-8192 32768 131072 250000} --gen 256 --repeats 2 --chars-per-token 2.9 \
    --sampling "$samp" --label "$lab" --out "$R/speed.jsonl" || rc=$?
else
  raw=; case $arm in nib*) raw=--raw ;; esac
  python3 "$R/gsm8k_http.py" 4444 "$G" --count 192 --max-tokens 4096 $raw --out "$R/gsm-$lab.jsonl" | tail -n 1 || rc=$?
  # 4.85 chars a token for the GSM8K haystack (2.9 put a 250K target at ~148K tokens in the nib trial)
  python3 "$R/needle_http.py" 4444 "$G" --depths ${NDEPTHS:-32000 128000 245000} --cases 3 --needles 4 --chars-per-token 4.85 \
    --out "$R/needle-$lab.jsonl" | tail -n 1 || rc=$?
fi
echo "$lab $mode $(rocm-smi --showmemuse | grep 'VRAM%')" >> "$R/conditions.txt"
kill -INT "$NIB_PID"; sleep 8; kill -9 "$NIB_PID" 2>/dev/null; wait "$NIB_PID" 2>/dev/null
pkill -9 -x nib; pkill -9 -x maya-ik2; pkill -9 -x tintero; sleep 4
echo "$(date -Is) $arm end load $(cut -d' ' -f1-3 /proc/loadavg)" >> "$R/conditions.txt"
exit $rc
