#!/usr/bin/env bash
# Serialize GPU jobs on one RX 7900 XTX with an exclusive flock, so two benchmarks never overlap.
#
# usage: bench/gpu_queue.sh [--allow-running] -- <command> [args...]
#        bench/gpu_queue.sh [--allow-running] --runner <script> <arm1> <arm2> ...
#
# --runner runs `<script> <arm>` once per arm in order (e.g. `ctl cand ctl` for an A-B-A run)
# and stops at the first failing arm. The lock is held for the whole job, which waits for any
# job already holding it. Lock file: $GPU_QUEUE_LOCK, else
# ${XDG_RUNTIME_DIR:-/tmp}/rx7900xtx-gpu-$UID.lock.
# Before running, the queue refuses when a server is already up (`pgrep -x
# "llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite"`, exact names only);
# --allow-running skips that check, e.g. for a job that attaches to a running server on purpose.
# Stopping a job: send SIGINT (Ctrl-C) and let it drain. maya-ik2 can take up to 60 s to finish
# a prefill; never SIGKILL a server mid-prefill (it can leave the GPU in a bad state).
# Logs a start/end timestamp and the exit code on stderr; exits with the job's exit code.
set -euo pipefail

allow_running=0
runner=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --allow-running) allow_running=1; shift ;;
    --runner) runner="${2:?--runner needs a script}"; shift 2; break ;;
    --) shift; break ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) break ;;
  esac
done
[[ $# -gt 0 ]] || { echo "gpu_queue: nothing to run (see --help)" >&2; exit 2; }

lock="${GPU_QUEUE_LOCK:-${XDG_RUNTIME_DIR:-/tmp}/rx7900xtx-gpu-${UID}.lock}"
exec 9>"$lock"
echo "gpu_queue: waiting for $lock" >&2
flock 9

if [[ $allow_running -eq 0 ]] && pgrep -x "llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite|amd-engine-serv" >/dev/null; then
  echo "gpu_queue: a server is already running (pgrep -x); stop it or pass --allow-running" >&2
  exit 3
fi

stamp() { date +%s.%N; }
run_one() {
  local rc=0
  echo "gpu_queue: start $(stamp) $*" >&2
  "$@" || rc=$?
  echo "gpu_queue: end $(stamp) exit=$rc $*" >&2
  return "$rc"
}

if [[ -n "$runner" ]]; then
  for arm in "$@"; do run_one "$runner" "$arm"; done
else
  run_one "$@"
fi
