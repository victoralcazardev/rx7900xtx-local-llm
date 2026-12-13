#!/usr/bin/env bash
# 512K tiered-KV harness. Usage:
#   bench_512k_tiered.sh start <tag> [ctx=524288] [kv_hot=262144|none] [pf_max_tok=2048] [prefix_mb=4096]
#   bench_512k_tiered.sh stop            # SIGINT drain, never SIGKILL
#   bench_512k_tiered.sh snap            # one telemetry line to stdout
set -uo pipefail
ENG=${ENGINE_DIR:?set ENGINE_DIR to the amd-engine build directory}
MOD=${MODELS_ROOT:?set MODELS_ROOT}
NGRAM=$MOD/Qwen4-35B-A3B-GSQ-RCO/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf
DEV=/sys/class/drm/card1/device
HW=$DEV/hwmon/hwmon3
OUT=${OUT:-$PWD/512k}
mkdir -p "$OUT"

snap() {  # ts vram_mib gtt_mib memavail_mib majflt ngram_res_mib nvme_read_mib zram_orig_mib junction_c
  local pid majf=0
  pid=$(pgrep -x amd-engine-serv | head -1)
  [[ -n $pid ]] && majf=$(awk '{print $12}' /proc/$pid/stat 2>/dev/null)
  printf '%s %d %d %d %s %d %d %d %d\n' "$(date +%s)" \
    $(( $(<$DEV/mem_info_vram_used) >> 20 )) $(( $(<$DEV/mem_info_gtt_used) >> 20 )) \
    $(( $(awk '/MemAvailable/{print $2}' /proc/meminfo) >> 10 )) "${majf:-0}" \
    $(( $(fincore -bno RES "$NGRAM") >> 20 )) \
    $(( $(awk '$3=="nvme0n1"{print $6}' /proc/diskstats) / 2048 )) \
    $(( $(awk '{print $1}' /sys/block/zram0/mm_stat) >> 20 )) \
    $(( $(<$HW/temp2_input) / 1000 ))
}

case "${1:-}" in
start)
  tag=${2:?tag}; ctx=${3:-524288}; hot=${4:-262144}; pf=${5:-2048}; pmb=${6:-4096}
  if pgrep -x amd-engine-serv >/dev/null || pgrep -x llama-server >/dev/null; then echo "GPU server already running" >&2; exit 1; fi
  [[ $(cat $HW/power1_cap) == 272000000 ]] || { echo "power cap != 272 W" >&2; exit 1; }
  envs=(PF_MAX_TOK=$pf AMD_ENGINE_SSE_FIRST_FLUSH=1 AMD_ENGINE_ADAPT_MTP=1 AMD_ENGINE_PLE_POPULATE=0
        AMD_ENGINE_MVR_IQ_FAST=1 AMD_ENGINE_MVR_IQ_FUSED_GU=1 AMD_ENGINE_DENSE_VLPR=1 AMD_ENGINE_MV_DECODE_ONCE=1
        MVR_IQ_RPG_2048=16 MVR_IQ_RPG_512=64 ATTN_SPARSE_AHEAD=2)
  [[ $hot != none ]] && envs+=(KV_HOT=$hot)
  date '+%Y-%m-%d %H:%M:%S' > "$OUT/$tag.since"
  cd "$ENG"
  setsid systemd-inhibit --what=sleep:idle --mode=block --who=bench512k --why="512k tiered KV test" \
    env "${envs[@]}" ./amd-engine-server \
    --model $MOD/Qwen4-35B-A3B-abliterated-GSQ-RCO-SC117/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-abliterated-mtp20261207-00001-of-00002.gguf \
    --host 127.0.0.1 --port 8080 --ctx "$ctx" --kv q8 --spec 3 --prefill f16 --preload --margins 0.5,1,2 \
    --suffix hybrid:12 --prefix-cache-mb "$pmb" --draft-vocab "$ENG/draft_vocab_es_q4x.u32" \
    --mmproj $MOD/Qwen4-35B-A3B-GSQ-RCO/mmproj-Qwen4-35B-A3B-BF16.gguf --vision-reserve 2560 \
    --alias local-524k --temp 1.0 --top-k 20 > "$OUT/$tag.log" 2>&1 &
  echo "$tag" > "$OUT/current"
  # telemetry logger: dies on its own when the server is gone
  ( sleep 2; while pgrep -x amd-engine-serv >/dev/null; do snap; sleep 1; done ) > "$OUT/$tag.tele" 2>/dev/null &
  t0=$(date +%s.%N); sleep 2
  until curl -sf 127.0.0.1:8080/health >/dev/null; do
    pgrep -x amd-engine-serv >/dev/null || { echo "server died; see $OUT/$tag.log" >&2; exit 1; }
    sleep 0.5
  done
  awk -v a="$t0" -v b="$(date +%s.%N)" "BEGIN{printf \"ready in %.1f s\\n\", b-a+2}"
  ;;
stop)
  tag=$(cat "$OUT/current" 2>/dev/null)
  pkill -INT -x amd-engine-serv
  for _ in $(seq 60); do pgrep -x amd-engine-serv >/dev/null || break; sleep 1; done
  pgrep -x amd-engine-serv >/dev/null && echo "still running after 60 s (not killing)" >&2
  [[ -n $tag ]] && journalctl -k --no-pager --since "$(cat "$OUT/$tag.since")" | grep -v overlayfs > "$OUT/$tag.dmesg"
  echo "stopped; kernel lines: $(wc -l < "$OUT/$tag.dmesg" 2>/dev/null)"
  ;;
snap) echo "ts vram gtt memavail majflt ngram_res nvme_rd zram_orig junction"; snap ;;
*) sed -n '2,5p' "$0"; exit 2 ;;
esac
