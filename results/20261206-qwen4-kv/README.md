# Qwen4-35B-A3B stage 3 (2026-12-06): KV q8_0/q8_0 vs. q8_0/q4_0 on SC117, Avalon

**What**: KV cache type for the SC117 abliterated GSQ-RCO IQ3_XXS default candidate (sha256 `2904df73…`, see
[stage 2](../20261206-qwen4-quant-gate/README.md)) at 262,144 context.

**Conditions**: as stage 2 (RX 7900 XTX, 272 W, Avalon `fb78456b1`, one server on `127.0.0.1:8080`, `systemd-inhibit`),
driver [`raw/stage.sh`](raw/stage.sh), order q8q8-a (speed), q8q4 (speed, needles), q8q8-b (speed):

```bash
llama-server -m <SC117> --host 127.0.0.1 --port 8080 -c 262144 -fa on -np 1 -ngl all --spec-type draft-mtp \
  --spec-draft-n-max 2 --temp 1.0 --top-k 20 --min-p 0.0 -ctk q8_0 -ctv {q8_0|q4_0}
```

Speed and needles as stage 2 (`bench/depth_http.py`, 2 x 256 tokens at 33,006 / 259,186 prompt tokens; 4 needles at
2,055 / 28,430 / 113,879 / 228,322 tokens).

## Results

| KV K/V | 33K tg / pp | 259K tg (reps) / pp | KV buffer (server log) | Peak VRAM (desktop) | Needles |
|---|---:|---:|---:|---:|---:|
| **q8_0 / q8_0** (q8q8-a) | 116.6 / 2,291 | 106.2 (103.2, 109.2) / 2,118 | 3,474 MiB | 21,027 MiB (869) | 16/16 (stage 2, same flags) |
| q8_0 / q4_0 | 117.7 / 2,449 | 95.3 (106.8, 83.9) / 2,330 | 2,834 MiB | 20,939 MiB (1,904) | 16/16 |
| q8_0 / q8_0 (q8q8-b) | 97.3 (113.7, 80.9) / 1,869 | 61.5 / 1,387 | 3,474 MiB | 21,300 MiB (1,974) | — |

- q8q8-b is excluded: it took 112 s to become ready (57-58 s for the others), the desktop held ~2 GiB, and both depths
  ran 15-42% slow; the GPU was contended. It is kept in `raw/` as observed.
- q8_0/q4_0 saves 640 MiB of KV. Decode is not faster (33K within noise, 259K lower with one 83.9 rep); prefill
  +7-10%, near the ~6% session noise.
- Quality: the needle test does not separate them. Published on Qwen4-35B-A3B (Halocline, RTX 4090, wikitext 512-token
  chunks): k8v4 mean KLD +0.0043 over int8 KV, 95% CI [+0.0031, +0.0055]
  ([t-crypt/halocline](https://github.com/t-crypt/halocline)); KLD from KV quantization grows with context on other
  models ([E21Y](https://andrewroseit.com/posts/e21y-kv-cache-error-curve-16k-32k-64k-4b/)).
- Senior panel (3 models, blind, 2026-12-06): all three chose q8_0/q8_0; the 640 MiB solves no fit problem (3.5 GiB
  already free) and a q4_0 V cost at 200K+ is unmeasured.

**Conclusion**: keep `-ctk q8_0 -ctv q8_0`. Revisit q8_0/q4_0 only if a later setting needs the 640 MiB and a 200K+
KLD check on coding text shows negligible drift.
