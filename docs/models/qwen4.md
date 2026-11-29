# Qwen4 27B and Qwen4 Flash: compatibility notes

Release status of the Qwen4 line, the names that look like it, what may carry over from the Qwen3.8
predecessors as a *hypothesis to re-check*, and the day-one procedure. Nothing here is an adopted
setting; steps are owned by [`../sop/new-model.md`](../sop/new-model.md#qwen4-day-one-checklist).

## Status (2026-11-29): not released

- The Hugging Face query `curl -s 'https://huggingface.co/api/models?author=Qwen&search=Qwen4'` returns
  `[]` (run 2026-11-29; same result on 2026-10-23). No repository of the `Qwen` author matches `Qwen4`.
- Newest Qwen **text** repositories by creation date: `Qwen/Qwen3.8-27B` (2026-08-05) and
  `Qwen/Qwen3.8-Flash-Next` (2026-08-24). Read `createdAt`: `lastModified` is a bulk metadata touch
  (2026-11-07), not a release date.
- The Flash-Next card calls the model "this experimental preview of the architecture that will underpin
  Qwen4", so the architecture is public while the next model is not.
- `Qwen3.8-Flash` (without `-Next`) has no open weights: the card calls it "the official version based on
  Qwen3.8-Flash-Next", served by Qwen Cloud with 1M context.
- **Evidence gap**: `qwen.ai/blog` is JavaScript-rendered and could not be read on 2026-11-29, so a vendor
  announcement there is not ruled out. This status covers the open-weight repository list only.

## Names that are not Qwen4

| Name | What it actually is |
|---|---|
| llama.cpp `qwen4exp`, HF tag `qwen4_exp` | Qwen3.8-Flash-Next, the experimental architecture preview (tag read on its card 2026-11-29; llama.cpp's `qwen4exp` fixes are in [`DECISIONS.md`](../DECISIONS.md)) |
| `Harsha001/Qwen4-Flash-Next-ROCmFPX` | a third-party ROCm conversion, no Qwen weights published |
| `gxunda/Qwen4-27B-Upcycle-PLE` | an upcycle (continued training) of Qwen3.8-27B, not a new Qwen model |

A bare `search=Qwen4` listing also returns mirrors, finetunes and test fixtures: only `author=Qwen`
counts as a release.

## What transfers from the predecessors (re-check on the card, never copy)

**27B class.** Start from the current 27B profile, `qwen38-iq3s-mtp` / `262k-q8q51-mtp` on `hip-kvmix`:
KV `q8_0`/`q5_1`, MTP n=3, `-ub 256`, 262,144 context ([`qwen38-27b.md`](qwen38-27b.md)). Head dim 256
with GQA 6 is the only shape the `q5_1` V TILE path was measured on, so a different attention shape needs
the FA shape check first (checklist step 3).

**Flash class.** Qwen3.8-Flash-Next is a 125B MoE with 6B active per token, "plus 51B n-gram embedding
and 4B MTP" (card, 2026-11-29). It did not fit this 32 GiB host: its 39.4 GiB of experts exceeded GPU
caches plus page cache, so requests read the drive (2.6-12.8 tok/s) except the one set that fit RAM
([`strata-qwen-flash-next.md`](strata-qwen-flash-next.md)). A Qwen4 Flash of similar size meets the same
wall, in this order: llama.cpp `--n-cpu-moe`, then `--moe-cache-mib`, then Strata (checklist step 7), with
every model file on the NVMe.

## Day one

Execution order: [`../ENGINES-EXPERIMENTS.md`](../ENGINES-EXPERIMENTS.md#experiment-queue-2026-11-29) row
Q9. Adoption gate: the [2026-10-18 plan](../ENGINES-EXPERIMENTS.md#current-plan-2026-10-18) C1 — suite
pass rate at least the 27B's with no task lost, 262K kept, 240K tg >= 19.3 tok/s. Steps, card first:
[`../sop/new-model.md`](../sop/new-model.md#qwen4-day-one-checklist).

## Config template (not installed: no file exists yet)

Modeled on `[models.qwen38-iq3s-mtp]` and its `262k-q8q51-mtp` profile in `models.toml`. Every value
marked `# from the Qwen4 card` must come from the vendor card; the rest are 27B measurements to
re-check on release.

```toml
[models.qwen4-27b-<quant>-mtp]
gguf = "<Qwen4-27B>-<quant>-mtp.gguf"           # relative to models_root
backend = "hip"                                  # ROCm: 2-3.5x more tg than Vulkan (docs/measurements/engines.md)
mtp = true                                       # only if gguf_info.py shows nextn_predict_layers
# mmproj = "<mmproj-Qwen4-27B>-BF16.gguf"        # only if the card ships a vision encoder

[models.qwen4-27b-<quant>-mtp.sampling]
temp = <from the Qwen4 card>
top_p = <from the Qwen4 card>                    # omit the key if the card does not state it
top_k = <from the Qwen4 card>
min_p = 0.0                                      # reasoned exception: llama.cpp defaults to 0.05 (AGENTS.md)

[models.qwen4-27b-<quant>-mtp.profiles."262k-q8q51-mtp"]
backend = "hip-kvmix"
context = <native context from the Qwen4 card>   # then --fit on --fit-target <N> (new-model.md step 4)
kv = ["q8_0", "q5_1"]                            # 262K fit on the 27B; try q8_0/q8_0 first (step 4)
spec_n_max = 3                                   # 27B measurement, re-measure at 240K
spec_type = "draft-mtp,ngram-map-k4v"
vision = false
vram_gib = <measured peak, GiB>
flags = ["-ub", "256", "--cache-ram", "12288"]    # 27B measurements: re-check every flag in the new
                                                 # engine's --help, and the card's thinking controls
```

## How to re-check

```bash
# Released? A non-empty list means read the card before anything else (new-model.md step 1).
curl -s 'https://huggingface.co/api/models?author=Qwen&search=Qwen4'
# Newest Qwen repos with creation dates (lastModified is a bulk touch).
curl -s 'https://huggingface.co/api/models?author=Qwen&sort=createdAt&direction=-1&limit=10' \
  | python3 -c 'import json,sys;[print(m["createdAt"][:10],m["id"]) for m in json.load(sys.stdin)]'
```
