#!/usr/bin/env bash
# Wave 1 Task 2: Fail-fast A-B1-B2-A of Avalon bd30fae5f (default & GDN C64/F16/O16) vs 2526ed9b4
# on adopted Qwen4-35B-A3B SC117 IQ3_XXS + MTP 2026-12-07.
#
# Required env: ENG_OLD, ENG_NEW, MODEL
# Run under: systemd-inhibit --what=sleep:idle --mode=block bench/gpu_queue.sh -- bash <this>
set -euo pipefail

REPO="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
RAW_DIR="$REPO/results/20261208-avalon-rdna3-update/raw"
ABA_DIR="$RAW_DIR/aba"
COND="$RAW_DIR/conditions.txt"
VRAM_PATH="/sys/class/drm/card1/device/mem_info_vram_used"

: "${ENG_OLD:?set ENG_OLD}"
: "${ENG_NEW:?set ENG_NEW}"
: "${MODEL:?set MODEL}"

mkdir -p "$ABA_DIR"

SAMP='{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
INSTR_CODE="Write a self-contained Python 3.11 module (no prose before or after the code) implementing an in-memory LRU+TTL cache with thread-safe get/put/delete, hit/miss stats, and unittest tests."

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
    swapon --show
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

# run_arm <label> <engine_dir> <mode:warmup|aba|needles> <env_prefix:none|gdn>
run_arm() {
  local label="$1" eng="$2" mode="$3" env_mode="$4"
  log_conditions "$label"
  local desktop_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local pid="" mon=""
  trap 'stop_server "$pid" "$mon"' RETURN

  echo "desktop_vram_MiB=$desktop_vram mode=$mode engine=$(basename "$eng") env=$env_mode" > "$ABA_DIR/$label.session.txt"
  local -a env_cmd=()
  if [[ "$env_mode" == "gdn" ]]; then
    env_cmd=(env GGML_CUDA_GDN_C64=1 GGML_CUDA_GDN_F16=1 GGML_CUDA_GDN_O16=1)
  fi

  "${env_cmd[@]}" "$eng/llama-server" -m "$MODEL" --host 127.0.0.1 --port 8080 \
    -c 262144 -ctk q8_0 -ctv q8_0 \
    -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
    --temp 1.0 --top-k 20 --min-p 0.0 \
    --cache-ram 6144 -b 4096 -ub 4096 \
    --spec-type draft-mtp --spec-draft-n-max 2 \
    > "$ABA_DIR/$label.server.log" 2>&1 &
  pid=$!

  ( while kill -0 "$pid" 2>/dev/null; do cat "$VRAM_PATH"; sleep 1; done ) > "$ABA_DIR/$label.vram.txt" &
  mon=$!

  local ok="" i=0
  for i in $(seq 1 300); do
    if curl -sf http://127.0.0.1:8080/health >/dev/null; then ok=1; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  if [ -z "$ok" ]; then
    echo "ERROR [$label]: server not ready within 300s" >&2
    tail -30 "$ABA_DIR/$label.server.log" >&2 || true
    exit 4
  fi

  local idle_vram=$(( $(cat "$VRAM_PATH") / 1048576 ))
  local maj_ready
  maj_ready="$(read_majflt "$pid")"
  echo "ready_s=$i idle_vram_MiB=$idle_vram majflt_ready=$maj_ready" >> "$ABA_DIR/$label.session.txt"

  if [[ "$mode" == "warmup" ]]; then
    timeout --signal=INT 300 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 --gen 128 --repeats 1 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --label "$label" --out "$ABA_DIR/$label.prose.jsonl"
  elif [[ "$mode" == "aba" ]]; then
    # Greedy fib(n) parity check (<=120s)
    timeout --signal=INT 120 python3 - "$ABA_DIR/$label.greedy.json" <<'PY'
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
    # Prose 33K & 260K
    timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 207500 --gen 256 --repeats 2 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --label "${label}-prose" --out "$ABA_DIR/$label.prose.jsonl"

    # Fail-fast check on prose vs A1 before spending time on code
    if [[ "$label" == B* ]] && [[ -f "$ABA_DIR/A1-2526ed9b4.prose.jsonl" ]]; then
      if ! python3 - "$ABA_DIR" "$label" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
lbl = sys.argv[2]
g_ref = json.loads((d / "A1-2526ed9b4.greedy.json").read_text())["content"]
g_cur = json.loads((d / f"{lbl}.greedy.json").read_text())["content"]
if g_ref != g_cur:
    print(f"FAIL-FAST [{lbl}]: greedy fib(n) diverged from A1")
    sys.exit(1)
def load(p):
    return {r["depth"]: r for r in (json.loads(l) for l in p.read_text().splitlines() if l.strip())}
a1 = load(d / "A1-2526ed9b4.prose.jsonl")
cur = load(d / f"{lbl}.prose.jsonl")
for depth in sorted(cur):
    dpp = (cur[depth]["pp"] - a1[depth]["pp"]) / a1[depth]["pp"] * 100
    dtg = (cur[depth]["tg"] - a1[depth]["tg"]) / a1[depth]["tg"] * 100
    print(f"CHECK [{lbl}] prose depth={depth}: pp={cur[depth]['pp']:.1f} ({dpp:+.2f}%) tg={cur[depth]['tg']:.2f} ({dtg:+.2f}%) loops={cur[depth]['loops']}")
    if cur[depth]["loops"] > 0 or dpp < -3.0 or dtg < -3.0:
        print(f"FAIL-FAST [{lbl}]: prose regressed >3% or looped vs A1")
        sys.exit(1)
PY
      then
        echo "fail_fast=prose" >> "$ABA_DIR/$label.session.txt"
        local maj_end peak peak_mib free_mib
        maj_end="$(read_majflt "$pid")"
        peak="$(sort -n "$ABA_DIR/$label.vram.txt" | tail -1)"
        peak_mib=$(( peak / 1048576 ))
        free_mib=$(( 24560 - peak_mib ))
        echo "peak_vram_MiB=$peak_mib free_MiB=$free_mib majflt_end=$maj_end" >> "$ABA_DIR/$label.session.txt"
        echo "majflt[$label]: ready=$maj_ready end=$maj_end peak_vram_MiB=$peak_mib free_MiB=$free_mib FAIL_FAST" >> "$COND"
        stop_server "$pid" "$mon"; pid=""; mon=""; trap - RETURN
        return 0
      fi
    fi

    # Code 33K & 260K
    timeout --signal=INT 600 python3 "$REPO/bench/depth_http.py" 8080 \
      --depths 26938 207500 --gen 256 --repeats 2 \
      --chars-per-token 3.4 --timing-mode timings \
      --sampling "$SAMP" --instruction "$INSTR_CODE" \
      --label "${label}-code" --out "$ABA_DIR/$label.code.jsonl"
  elif [[ "$mode" == "needles" ]]; then
    timeout --signal=INT 600 python3 "$REPO/results/20261207-qwen4-avalon-rocm102-mtp1207/raw/needles_check.py" \
      --port 8080 --label "$label" --sampling "$SAMP" \
      --out "$ABA_DIR/$label.needles.jsonl" --timeout 300
  fi

  local maj_end peak peak_mib free_mib
  maj_end="$(read_majflt "$pid")"
  peak="$(sort -n "$ABA_DIR/$label.vram.txt" | tail -1)"
  peak_mib=$(( peak / 1048576 ))
  free_mib=$(( 24560 - peak_mib ))
  echo "peak_vram_MiB=$peak_mib free_MiB=$free_mib majflt_end=$maj_end" >> "$ABA_DIR/$label.session.txt"
  echo "majflt[$label]: ready=$maj_ready end=$maj_end peak_vram_MiB=$peak_mib free_MiB=$free_mib" >> "$COND"
  cat "$ABA_DIR/$label.session.txt"
  stop_server "$pid" "$mon"
  pid=""; mon=""
  trap - RETURN
}

echo "=== PART 0: Warmup (discarded) ==="
run_arm "warmup-discard" "$ENG_NEW" warmup none

echo "=== PART 1: A-B1-B2-A ==="
run_arm "A1-2526ed9b4"     "$ENG_OLD" aba none
run_arm "B1-bd30fae5f-def" "$ENG_NEW" aba none
run_arm "B2-bd30fae5f-gdn" "$ENG_NEW" aba gdn
run_arm "A2-2526ed9b4"     "$ENG_OLD" aba none

echo "=== PART 2: A-B-A Scorecard & Winner Selection ==="
WINNER="$(python3 - "$ABA_DIR" <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
def load(name, kind):
    p = d / f"{name}.{kind}.jsonl"
    if not p.exists():
        return None
    return {r["depth"]: r for r in (json.loads(l) for l in p.read_text().splitlines() if l.strip())}

a1p, a2p = load("A1-2526ed9b4", "prose"), load("A2-2526ed9b4", "prose")
a1c, a2c = load("A1-2526ed9b4", "code"),  load("A2-2526ed9b4", "code")
g_ref = json.loads((d / "A1-2526ed9b4.greedy.json").read_text())["content"]
g_a2  = json.loads((d / "A2-2526ed9b4.greedy.json").read_text())["content"]
print(f"GREEDY A1==A2: {g_ref == g_a2} (len={len(g_ref or '')})", file=sys.stderr)

best_arm = "NONE"
best_score = 0.0
for arm in ("B1-bd30fae5f-def", "B2-bd30fae5f-gdn"):
    bp, bc = load(arm, "prose"), load(arm, "code")
    g_b = json.loads((d / f"{arm}.greedy.json").read_text())["content"]
    g_ok = (g_b == g_ref)
    if not bp or not bc or not g_ok:
        print(f"ARM {arm}: SKIP/FAIL_FAST greedy_ok={g_ok} has_code={bc is not None}", file=sys.stderr)
        continue
    deltas = []
    min_delta = 999.0
    loops = 0
    for kind, a1, a2, b in (("prose", a1p, a2p, bp), ("code", a1c, a2c, bc)):
        for depth in sorted(b):
            a_pp = 0.5 * (a1[depth]["pp"] + a2[depth]["pp"])
            a_tg = 0.5 * (a1[depth]["tg"] + a2[depth]["tg"])
            dpp = (b[depth]["pp"] - a_pp) / a_pp * 100
            dtg = (b[depth]["tg"] - a_tg) / a_tg * 100
            loops += b[depth]["loops"]
            deltas.extend([dpp, dtg])
            min_delta = min(min_delta, dpp, dtg)
            print(f"ABA {arm} {kind} depth={depth}: pp A={a_pp:.1f} B={b[depth]['pp']:.1f} ({dpp:+.2f}%) | tg A={a_tg:.2f} B={b[depth]['tg']:.2f} ({dtg:+.2f}%) | loops={b[depth]['loops']}", file=sys.stderr)
    mean_delta = sum(deltas) / len(deltas)
    beats_both = True
    for kind, a1, a2, b in (("prose", a1p, a2p, bp), ("code", a1c, a2c, bc)):
        for depth in sorted(b):
            if b[depth]["pp"] < min(a1[depth]["pp"], a2[depth]["pp"]) * 0.99 or b[depth]["tg"] < min(a1[depth]["tg"], a2[depth]["tg"]) * 0.99:
                beats_both = False
    print(f"SUMMARY {arm}: mean_delta={mean_delta:+.2f}% min_delta={min_delta:+.2f}% loops={loops} greedy_ok={g_ok} beats_floor={beats_both}", file=sys.stderr)
    if loops == 0 and g_ok and min_delta > -1.0 and mean_delta > best_score:
        best_score = mean_delta
        best_arm = arm
print(best_arm)
PY
)"

echo "SELECTED_NEEDLES_ARM=$WINNER" | tee -a "$COND"
if [[ "$WINNER" == "B1-bd30fae5f-def" ]]; then
  run_arm "B1-bd30fae5f-def-needles" "$ENG_NEW" needles none
elif [[ "$WINNER" == "B2-bd30fae5f-gdn" ]]; then
  run_arm "B2-bd30fae5f-gdn-needles" "$ENG_NEW" needles gdn
else
  echo "No B arm beat control cleanly; running 16/16 needles on B1-bd30fae5f-def for completeness? NO (fail-fast: keep 2526ed9b4)." | tee -a "$COND"
fi
echo "WAVE1_TASK2_COMPLETE"
