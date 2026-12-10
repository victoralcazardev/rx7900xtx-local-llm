# SOP: measure Vulkan vs. HIP to decide a model's backend

**The backend is decided by measuring with `llama-bench`, not assumed.** Vulkan supports every
K/V mix out of the box, but each model gets compared before `backend` is set in `models.toml`. HIP
was adopted for the current profile by measurement (see `docs/DECISIONS.md`, 2026-09-24 and
2026-09-29).

## Steps

1. **Run `llama-bench` with both binaries**, same model, same parameter range (full protocol in
   `docs/measurements/engines.md`):
   ```bash
   # Vulkan
   <engine-vulkan>/llama-bench -m <models_root>/<model>.gguf \
       -ngl 999 -fa 0,1 -p 512 -n 128 -d 0,4096,16384 -ctk f16,q8_0 -ctv f16,q8_0 -r 5 -o json > vulkan.json

   # ROCm/HIP
   <engine-hip>/llama-bench -m <models_root>/<model>.gguf \
       -ngl 999 -fa 0,1 -p 512 -n 128 -d 0,4096,16384 -ctk f16,q8_0 -ctv f16,q8_0 -r 5 -o json > hip.json
   ```

2. **For MTP**, `llama-bench` has no `--spec-type`: measure with a real `llama-server`, with and
   without `--spec-type draft-mtp`, in each single-backend binary separately (never a dual binary —
   issue #23199, `docs/measurements/engines.md`).

3. **Compare generation tok/s (`-n 128`) at the context depth you'll actually use** (`-d`), not just
   at `-d 0`: the Vulkan/ROCm gap is not constant across model sizes — see
   `docs/measurements/engines.md` for the measured gap on this GPU.

4. **Record the result in `docs/measurements/engines.md`**: model, backend, `-d`, `-ctk`/`-ctv`,
   prefill/generation tok/s, date, engine version.

5. **Set `backend` in `models.toml`** to the winner. If they're close (<5%), prefer HIP if it's
   already ahead on this system (see `docs/measurements/engines.md` for why), or Vulkan for its
   wider K/V mix support if no build with the mix you need exists yet.

6. **Control the noise**: run the two binaries as `ctl -> cand -> ctl` through
   [`bench/gpu_queue.sh`](../../bench/gpu_queue.sh) when the gap is under 10%, decompose decode as
   tok/s per step before blaming the backend, and apply the six gates of
   [`optimize-setup.md`](optimize-setup.md) before wiring the model in.

## How to verify

- `docs/measurements/engines.md` has a new row with date and engine version.
- `python3 scripts/check-sync.py` stays OK after changing `backend` in `models.toml`.

## Known errors

- **Quantized `-ctv` without `-fa 1`**: fails with "requires Flash Attention" — expected (see
  `docs/measurements/engines.md`), not a backend fault.
- **Comparing only at `-d 0`**: doesn't represent real long-context use; always include at least one
  `-d` close to the target profile (128K or 200K+).
- **Orphan server holding the GPU queue lock**: under `set -e` a failing step skips a `RETURN`
  trap. Use an `EXIT` trap that stops only the server PID the script started (not `pkill -x
  llama-server`, which also kills a pre-existing server the guard was protecting).
- **Desktop-VRAM guard (+500 MiB) trips mid-run**: a browser opened during the run adds ~600 MiB
  (2026-12-10, B7 attempt 1). Ask for GPU apps to stay closed; rerun the whole sequence.
- **Depth overflows the context**: `bench/depth_http.py` depths are in corpus units, so a grown
  `docs/` corpus can exceed `-c` (207500 tokenized to 262,750 > 262,144 on 2026-12-10); check the
  logged prompt tokens and lower the depth (204500 ≈ 259K).
- **Draft acceptance from `/metrics`**: `llamacpp:spec_decode_num_draft_tokens_total` and
  `llamacpp:spec_decode_num_accepted_tokens_total` (Avalon `26bffaeb4`).
