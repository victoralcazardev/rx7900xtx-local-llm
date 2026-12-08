# 2026-12-08: Qwen4-35B-A3B 0-VRAM CPU Vision on Avalon `2526ed9b4`

**Setup:** `qwen4-sc117-avalon` / `262k` on **Avalon `2526ed9b4`** (ROCm 10.2.0, `gfx1100`, 272 W cap)
with `ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF` `mmproj-Qwen4-35B-A3B-BF16.gguf` (902,822,048 B, sha256
`93d26db1...`) and `--no-mmproj-offload` in `models.toml`.

## Decision

**Adopted into the default `qwen4-sc117-avalon` / `262k` profile.** Vision runs on the CPU with
**0 MiB `mmproj` VRAM**, describes a 4-quadrant test PNG accurately in **1.09 s** (~0.72 s CPU
encode), and leaves text-only MTP decode unchanged (**150.7 tok/s** smoke, **184.2 tok/s** coding
prompt, 89.1% draft acceptance).

## Verification

Command verified via `LOCAL_MANIFEST=local.linux.toml python3 scripts/launch.py --dry-run`:

```bash
llama-server -m ~/models/Qwen4-35B-A3B-abliterated-GSQ-RCO-SC117/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-abliterated-mtp20261207-00001-of-00002.gguf \
  --port 8080 -c 262144 -ctk q8_0 -ctv q8_0 \
  --mmproj ~/models/Qwen4-35B-A3B-GSQ-RCO/mmproj-Qwen4-35B-A3B-BF16.gguf \
  --temp 1.0 --top-k 20 --min-p 0.0 -fa on -np 1 --ctx-checkpoints 10 -ngl all --metrics \
  --spec-type draft-mtp --spec-draft-n-max 2 --cache-ram 6144 -b 4096 -ub 4096 --no-mmproj-offload
```

| Check | Result |
|---|---|
| `/props` `modalities` | `{"vision": true, "video": true, "audio": false}` |
| Process VRAM (loaded / post-vision) | **19,223.3 MiB / 19,286.4 MiB** (0 MiB `mmproj` on `ROCm0`; below Wave 4 non-vision peak 19,615.6 MiB) |
| 256x256 4-quadrant PNG description | Exact: `- Top-left: red / - Top-right: green / - Bottom-left: blue / - Bottom-right: yellow` |
| Vision latency / prompt eval / decode | **1.09 s** wall (~0.72 s CPU encode, 889.2 ms total prompt eval for 121 tokens, **119.2 tok/s** decode, MTP 14/18 accepted) |
| Post-vision text-only coding prompt | **184.2 tok/s** (256 tokens, MTP 163/183 = 89.1% accepted) |
| `scripts/smoke.py qwen4-sc117-avalon` | `OK`, **150.7 tok/s** |

Raw output: [`raw/vision_test.json`](raw/vision_test.json). Owner doc: [`docs/models/qwen4.md`](../../docs/models/qwen4.md).
