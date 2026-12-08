#!/usr/bin/env bash
# Wave 3 Task 8: Avalon ROCm 10.2 A-B-A vs fb78456b1 + MTP 2026-12-07 sweep (embedded n=1..4 + conditional -md Q8_0).
#
# Required env: ENG_OLD, ENG_NEW, MODEL_DEC6, MODEL_DEC7, MTP_Q8
# Run under: systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- bash <this>
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw"
ABA_DIR="$RAW_DIR/aba"
MTP_DIR="$RAW_DIR/mtp"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

: "${ENG_OLD:?set ENG_OLD}"
: "${ENG_NEW:?set ENG_NEW}"
: "${MODEL_DEC6:?set MODEL_DEC6}"
: "${MODEL_DEC7:?set MODEL_DEC7}"
: "${MTP_Q8:?set MTP_Q8}"

mkdir -p "$ABA_DIR" "$MTP_DIR"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
INSTR_CODE="Write a self-contained Python 3.11 module (no prose before or after the code) implementing an in-memory LRU+TTL cache with thread-safe get/put/delete, hit/miss stats, and unittest tests."
INSTR_COPY="Quote verbatim the 'Flags and why' markdown table and the 'Open questions' section from the documentation above, then update the '-ub' note to '-b 4096 -ub 4096'."

BASE_DESKTOP_VRAM=$(( $(cat "$VRAM_PATH") / 1048576 ))

log_conditions() {
  local tag="$1"
  local procs cap vram
  procs="$(pgrep -a -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite|ffmpeg' || true)"
  cap="$(cat /sys/class/drm/card1/device/hwmon/hwmon*/power1_cap)"
  vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  {
    echo "=== $(date -Iseconds) $tag ==="
    echo "pgrep: ${procs:-NONE}"
    echo "power1_cap: $cap"
    echo "desktop_vram_MiB: $vram (baseline: $BASE_DESKTOP_VRAM)"
    free -h
  } >> "$COND"
  if pgrep -x ffmpeg >/dev/null; then
    echo "ABORT [$tag]: ffmpeg active" >&2; exit 10
  fi
  if [[ "$cap" != "272000000" ]]; then
    echo "ABORT [$tag]: power1_cap=$cap != 272000000" >&2; exit 11
  fi
  if (( vram - BASE_DESKTOP_VRAM > 500 )); then
    echo "ABORT [$tag]: desktop VRAM jumped +$(( vram - BASE_DESKTOP_VRAM )) MiB (>500 MiB)" >&2; exit 12
  fi
  if pgrep -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite' >/dev/null; then
    echo "ABORT [$tag]: GPU server still running" >&2; exit 3
  fi
}

read_majflt() {
  local pid="$1"
  if [[ -r "/proc/$pid/stat" ]]; then
    awk '{print $12}' "/proc/$pid/stat"
  else
    echo "na"
  fi
}

stop_server() {
  local pid="$1" mon="$2"
  [ -n "$mon" ] && kill "$mon" 2>/dev/null || true
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 30); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
      sleep 3
    fi
    wait "$pid" 2>/dev/null || true
  fi
  if pgrep -x 'llama-server|maya-ik2|maya-qwen4moe|nib|strata|strata-q4-lite' >/dev/null; then
    echo "ERROR: GPU server still alive after teardown" >&2; exit 13
  fi
  if ss -tln 2>/dev/null | grep -q ':8080 '; then
    sleep 2
  fi
}

# run_arm <outdir> <label> <engine_dir> <model_path> <mode:warmup|aba|mtp> <extra_server_args...>
run_arm() {
  local outdir="$1" label="$2" eng="$3" model="$4" mode="$5"
  shift 5
  log_conditions "$label"
  local desktop_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local pid="" mon=""
  trap 'stop_server "$pid" "$mon"' RETURN

  echo "desktop_vram_MiB=$desktop_vram mode=$mode engine=$(basename "$eng") model=$(basename "$model") extra=$*" > "$outdir/$label.session.txt"
  "$eng/llama-server" -m "$model" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 \
    -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
    --temp 1.0 --top-k 20 --min-p 0.0 \
    --cache-ram 6144 -b 4096 -ub 4096 \
    "$@" \
    > "$outdir/$label.server.log" 2>&1 &
  pid=$!

  ( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$outdir/$label.vram.txt" &
  mon=$!

  local ok="" i=0
  for i in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if [ -z "$ok" ]; then
    echo "ERROR [$label]: server not ready within 300s" >&2
    tail -30 "$outdir/$label.server.log" >&2 || true
    exit 4
  fi

  local idle_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local maj_ready
  maj_ready="$(read_majflt "$pid")"
  echo "ready_s=$i idle_vram_MiB=$idle_vram majflt_ready=$maj_ready" >> "$outdir/$label.session.txt"

  if [[ "$mode" == "warmup" ]]; then
    timeout --signal=INT 300 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 --gen 128 --repeats 1 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --label "$label" --out "$outdir/$label.speed.jsonl"
  elif [[ "$mode" == "aba" ]]; then
    timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 209951 --gen 256 --repeats 2 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --label "$label" --out "$outdir/$label.speed.jsonl"
  elif [[ "$mode" == "mtp" ]]; then
    # Greedy parity check (<=120s)
    timeout --signal=INT 120 python3 - "$outdir/$label.greedy.json" <<'PY'
import json, sys, urllib.request
body = {
    "messages": [{"role": "user", "content": "Write a Python function fib(n) returning the n-th Fibonacci number iteratively. Code only."}],
    "max_tokens": 128,
    "temperature": 0.0,
    "seed": 42,
    "chat_template_kwargs": {"enable_thinking": False},
}
req = urllib.request.Request("http://127.0.0.1:8080/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
with urllib.request.urlopen(req, timeout=120) as resp:
    r = json.load(resp)
out = {"content": r["choices"][0]["message"].get("content"), "timings": r.get("timings")}
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    json.dump(out, fh, indent=2)
PY
    timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 209951 --gen 256 --repeats 2 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --instruction "$INSTR_CODE" \
      --label "${label}-code" --out "$outdir/$label.code.jsonl"
    timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 209951 --gen 256 --repeats 2 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --instruction "$INSTR_COPY" \
      --label "${label}-copy" --out "$outdir/$label.copy.jsonl"
  fi

  local maj_end
  maj_end="$(read_majflt "$pid")"
  local peak
  peak="$(sort -n "$outdir/$label.vram.txt" | tail -1)"
  local peak_mib=$(( peak / 1048576 ))
  local free_mib=$(( 24560 - peak_mib ))
  echo "peak_vram_MiB=$peak_mib free_MiB=$free_mib majflt_end=$maj_end" >> "$outdir/$label.session.txt"
  echo "majflt[$label]: ready=$maj_ready end=$maj_end peak_vram_MiB=$peak_mib free_MiB=$free_mib" >> "$COND"
  cat "$outdir/$label.session.txt"
  stop_server "$pid" "$mon"
  pid=""; mon=""
  trap - RETURN
}

echo "=== PART 0: Page-cache warmup (discarded) ==="
run_arm "$ABA_DIR" "warmup-discard" "$ENG_NEW" "$MODEL_DEC7" warmup --spec-type draft-mtp --spec-draft-n-max 2

echo "=== PART 1: A-B-A (fb78456b1+Dec6 -> new+Dec7 -> fb78456b1+Dec6) ==="
run_arm "$ABA_DIR" "A1-fb78456b1-dec6" "$ENG_OLD" "$MODEL_DEC6" aba --spec-type draft-mtp --spec-draft-n-max 2
run_arm "$ABA_DIR" "B-2526ed9b4-dec7"  "$ENG_NEW" "$MODEL_DEC7" aba --spec-type draft-mtp --spec-draft-n-max 2
run_arm "$ABA_DIR" "A2-fb78456b1-dec6" "$ENG_OLD" "$MODEL_DEC6" aba --spec-type draft-mtp --spec-draft-n-max 2

echo "=== Check A-B-A regression gate (>5% regression aborts) ==="
python3 - "$ABA_DIR" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
def load(name):
    return {r["depth"]: r for r in (json.loads(l) for l in (d / f"{name}.speed.jsonl").read_text().splitlines() if l.strip())}
a1, b, a2 = load("A1-fb78456b1-dec6"), load("B-2526ed9b4-dec7"), load("A2-fb78456b1-dec6")
for depth in sorted(b):
    a_pp = 0.5 * (a1[depth]["pp"] + a2[depth]["pp"])
    a_tg = 0.5 * (a1[depth]["tg"] + a2[depth]["tg"])
    d_pp = (b[depth]["pp"] - a_pp) / a_pp * 100
    d_tg = (b[depth]["tg"] - a_tg) / a_tg * 100
    print(f"ABA depth={depth} (ptok={b[depth]['prompt_tokens']}): pp A={a_pp:.1f} B={b[depth]['pp']:.1f} ({d_pp:+.2f}%) | tg A={a_tg:.2f} B={b[depth]['tg']:.2f} ({d_tg:+.2f}%) | loops={b[depth]['loops']}")
    if d_pp < -5.0 or d_tg < -5.0 or b[depth]["loops"] > 0:
        sys.exit(f"ABORT: A-B-A gate failed at depth {depth}: d_pp={d_pp:+.2f}% d_tg={d_tg:+.2f}% loops={b[depth]['loops']}")
PY

echo "=== PART 2: Embedded MTP 2026-12-07 sweep (n=1, 2, 3, 4) ==="
for n in 1 2 3 4; do
  run_arm "$MTP_DIR" "emb-n${n}" "$ENG_NEW" "$MODEL_DEC7" mtp --spec-type draft-mtp --spec-draft-n-max "$n"
done

echo "=== PART 3: Conditional external -md Q8_0 (only if >=3584 MiB free VRAM at 262K peak) ==="
FREE_B=$(grep -oE 'free_MiB=[0-9]+' "$ABA_DIR/B-2526ed9b4-dec7.session.txt" | cut -d= -f2)
FREE_N2=$(grep -oE 'free_MiB=[0-9]+' "$MTP_DIR/emb-n2.session.txt" | cut -d= -f2)
MIN_FREE=$(( FREE_B < FREE_N2 ? FREE_B : FREE_N2 ))
echo "Measured card-wide free VRAM on new Avalon: B=${FREE_B} MiB, emb-n2=${FREE_N2} MiB (min=${MIN_FREE} MiB, threshold=3584 MiB)" | tee -a "$COND"
if (( MIN_FREE >= 3584 )); then
  for n in 2 3 4; do
    run_arm "$MTP_DIR" "md-q8-n${n}" "$ENG_NEW" "$MODEL_DEC7" mtp \
      -md "$MTP_Q8" -ctkd q8_0 -ctvd q8_0 -ubd 1024 \
      --spec-type draft-mtp --spec-draft-n-max "$n"
  done
else
  echo "SKIP -md Q8_0: min free VRAM ${MIN_FREE} MiB < 3584 MiB (3.5 GiB gate)" | tee -a "$COND"
fi

echo "=== Summary ==="
python3 - "$MTP_DIR" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
greedies = {}
for g in sorted(d.glob("*.greedy.json")):
    greedies[g.stem] = json.loads(g.read_text())["content"]
base_k = next(iter(greedies))
for k, v in greedies.items():
    print(f"GREEDY {k}: identical_to_{base_k}={v == greedies[base_k]} len={len(v or '')}")
for arm in sorted({p.name.split(".")[0] for p in d.glob("*.code.jsonl")}):
    code = {r["depth"]: r for r in (json.loads(l) for l in (d / f"{arm}.code.jsonl").read_text().splitlines() if l.strip())}
    copy = {r["depth"]: r for r in (json.loads(l) for l in (d / f"{arm}.copy.jsonl").read_text().splitlines() if l.strip())}
    sess = (d / f"{arm}.session.txt").read_text().splitlines()[-1]
    print(f"ARM {arm}: code 33K={code[26938]['tg']:.2f} 259K={code[209951]['tg']:.2f} (pp {code[26938]['pp']:.0f}/{code[209951]['pp']:.0f}) | copy 33K={copy[26938]['tg']:.2f} 259K={copy[209951]['tg']:.2f} | {sess}")
PY
echo "TASK_8_COMPLETE"
