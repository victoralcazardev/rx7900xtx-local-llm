# Qwen3.8-27B: measured reference, not a listed setup

Qwen3.8-27B stopped being a listed setup when Qwen4 took the default on 2026-12-06; its documentation moved
to [`../archive/qwen38-27b-2026.md`](../archive/qwen38-27b-2026.md) on 2026-12-08. Both aliases stay in
`models.toml`, launchable, on the `hip-kvmix` engine and the same profile `262k-q8q51-mtp` (`-c 262144`, KV
`q8_0`/`q5_1`, MTP n=3 with the n-gram map, `vram_gib` 22.2 measured):

- `qwen38-iq3s-mtp` — the stock ISTA-DASLab GSQ-RCO file, the **measured reference**: every 240K,
  retrieval and coding-suite number in `results/` was measured on it.
- `huihui-iq3s-mtp` — the abliterated Huihui file of the same base (same size, quant method, architecture,
  NextN head and template), measured at 64K fill only.

| File | SHA256 (this repository's copy) |
|---|---|
| `Qwen3.8-27B-GSQ-RCO-IQ3_S-mtp.gguf` (ISTA-DASLab) | `58fd826723939933dc86f45b7fe04545cbc2de1c70f6fe2cdd3858c87a98c12f` |
| `Huihui-Qwen3.8-27B-abliterated-GSQ-RCO-IQ3_S-mtp.gguf` ([huihui-ai](https://huggingface.co/huihui-ai/Huihui-Qwen3.8-27B-abliterated-GGUF)) | `eea0638e283433e27b0edbd409b552be467a75ecc777d91c51db554c0a644c19` |
| `mmproj-Qwen3.8-27B-BF16.gguf` (vision, off in the profile) | `13cb7bebccbd04afc8f4090cb949ecf8937cdf7377c5799b1a0c594e7c0d3e16` |

Launch either with `python3 scripts/launch.py <alias>`; `--dry-run` prints the command. Quant provenance for
the family: [`qwen38-27b-quants.md`](qwen38-27b-quants.md) (pointer stub).

**Durable lesson: 240K retrieval is not coding quality; the 6-task coding suite is the gate.** The 68/68
pooled retrieval matches from 32K to 240K (only 8/8 on the exact profile flags) are not a general
coding-quality evaluation; the suite last passed 6/6 on b11846 and has not run on the engine in use.

Full record — model, flags and their evidence, the 240K/empty-context/speculation numbers, the engine
history, the quant inventory and the 262K test ladder: [`../archive/qwen38-27b-2026.md`](../archive/qwen38-27b-2026.md).
