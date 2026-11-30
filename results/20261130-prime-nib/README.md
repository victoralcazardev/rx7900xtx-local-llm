# Inkling-2-Mini-Prime v1.1 on the Nib-Pack layout (2026-11-30)

**What**: `Inkling-2-Mini-Prime-v1.1-NVFP4-Mixed.gguf`, nokeepai's
[Inkling-2-Mini-Prime](https://huggingface.co/nokeepai/Inkling-2-Mini-Prime) v1.1 (the base model plus a
refusal-preserving, anti-over-thinking add-on) in the layout the nib engine reads. It is a byte copy of
degenmeowster's Nib-Pack `Inkling-2-Mini-NVFP4-Mixed.gguf` with Prime's 232 changed tensors written over it
at the same offsets: 120 attention projections, 24 `attn_rel`, 48 expert payloads and the 40 per-expert
`.scale` companions. Prime changes attention and experts only; every other tensor is byte-identical
between the two inputs, which is what makes the graft safe.

**Status: built and byte-verified, not measured.** No engine load, speed, GSM8K or refusal run yet (the
host was running a benchmark queue) and no `models.toml` entry. The pack's `mtp.safetensors` drafter and
`mmproj-Inkling-2-Mini-Q8_0.gguf` sit beside the file; neither was re-verified against Prime.

## Inputs

| Role | File | Size (B) | SHA-256 |
|---|---|---:|---|
| Layout and unchanged tensors (A) | [degenmeowster/Inkling-2-Mini-Nib-Pack](https://huggingface.co/degenmeowster/Inkling-2-Mini-Nib-Pack) `Inkling-2-Mini-NVFP4-Mixed.gguf` | 17,627,963,360 | `304d4fe3…0a48` |
| Changed tensors (B) | [km6slf/Inkling-2-Mini-Prime-NVFP4-GGUF](https://huggingface.co/km6slf/Inkling-2-Mini-Prime-NVFP4-GGUF) `Inkling-2-Mini-Prime-NVFP4-Q8_0.gguf` | 17,629,760,512 | `0769130b…c048` |

B is the file described in its own `README.md`: Prime's NVFP4 experts of layers 0-19 copied byte for byte,
everything else in Unsloth's `UD-Q4_K_XL` types.

## Output

| File | Size (B) | SHA-256 |
|---|---:|---|
| `Inkling-2-Mini-Prime-v1.1-NVFP4-Mixed.gguf` | 17,627,963,360 | `88fe60fa8d59fd86312aaecb1b2c81f67b1a16a88ba7344021dd2debe8794019` |

## Command

```bash
python3 results/20261130-prime-nib/raw/graft_prime_nib.py \
  ~/IA/Modelos/Inkling-2-Mini-Nib-Pack/Inkling-2-Mini-NVFP4-Mixed.gguf \
  ~/IA/Modelos/Inkling-2-Mini-Prime-km6slf/Inkling-2-Mini-Prime-NVFP4-Q8_0.gguf \
  ~/IA/Modelos/Inkling-2-Mini-Nib-Pack/Inkling-2-Mini-Prime-v1.1-NVFP4-Mixed.gguf
```

`--dry-run` stops after the classification and the gate. The script parses both GGUF headers (tensor name,
type, shape, offset, byte size), hashes all 744 tensors of each file and refuses to write unless every gate
row passes. Full run: [`raw/graft-run.txt`](raw/graft-run.txt); gate only: [`raw/classify.txt`](raw/classify.txt).

## Gate

| Class | Tensors | Rows |
|---|---:|---|
| identical bytes | 480 | untouched by Prime |
| differ, grafted | 232 | 120 attention projections (`attn_q/k/v/output/gate`), 24 `attn_rel`, 48 experts (`ffn_gate_up_exps`, `ffn_down_exps`), 40 expert `.scale` |
| type or shape mismatch | 32 | Nib-Pack Q8_0 where Prime has BF16, same shapes; A's bytes kept |
| only in A / only in B | 0 / 0 | |

- The 32 mismatches are `attn_sink_proj.weight` (all 24 layers) and `attn_{k,v}_conv_proj.weight`
  (layers 5, 11, 17, 23). The Nib-Pack keeps them Q8_0 because nib reads no BF16; Prime's file follows
  Unsloth's `UD-Q4_K_XL` layout, which keeps these small projections BF16. They are not grafted; A's
  Q8_0 bytes stay.
- Prime also recomputed the 40 per-expert F32 `.scale` companions (shape `(128,)`, one value per
  expert). B/A over all 5,120 values is 0.996057-1.004080, median 1.000007: the same quantity,
  recomputed for Prime's experts. nib scales an NVFP4 weight by its sub-block scale and then by that
  per-expert `scale2`, so payload and scale must travel together; copying the payload alone would
  rescale every expert by up to 0.4%.
- Both inputs use the same type-40 block (36 B per 64 elements: four packed UE4M3 sub-block scales,
  then 32 B of quads). Bytes 0-3 of the block hold 26-28 distinct UE4M3 codes with a zero sign bit in
  both files; bytes 4-35 are uniform. Every NVFP4 tensor differs between the inputs, so byte identity
  cannot show this by itself; nib's loader (`src/repack_soa.hip`, `src/gguf_loader.cpp`) expects
  exactly that block and both files fit it.
- The output keeps A's header byte for byte, so it still carries `general.name` "Inkling 2 Mini" and
  `general.sampling.top_k` 50, where Prime's file says "Inkling-2-Mini-Prime" and 0. Sampling is set
  in `models.toml`, not read from the GGUF here; the name is cosmetic.

## Verification

The write path copies A to `<out>.part`, overwrites the 232 tensor ranges (16,482,209,792 B) and renames.
It then re-hashes every tensor of the output: the 232 grafted tensors equal B, the other 512 equal A, the
header equals A's and the size equals A's byte for byte. An independent parser and hasher repeated the
tensor-by-tensor comparison with the same result. `python3 scripts/check-repo.py` and
`python3 -m unittest discover -s tests` (350 tests) pass.
