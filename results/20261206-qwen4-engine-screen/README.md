# Qwen4-35B-A3B stage 1: Avalon vs. llama.cpp mainline (2026-12-06)

**What:** stage 1 of the Qwen4 setup (`odd/tasks/qwen4-setup.md`, S10): the two candidate engines, one
session each, on the reference config (S9), with the same request body and the same prompt files —
decode (tg), prefill (pp) and VRAM at 7.8K / 33K / 138K / 259K, plus needle coherence at 2K / 30K /
114K / 228K. **Conclusion: Avalon `fb78456b1` wins at every depth (+47% to +208% decode, +5% to +137%
prefill); llama.cpp b13029 is killed under S10's >10%-at-two-depths rule.**

## Conditions

- RX 7900 XTX, 24,560 MiB (25,753,026,560 B), `gfx1100`, HIP device 0; `power1_cap` **272,000,000 µW (272 W)**
  from `/sys/class/drm/card1/device/hwmon/hwmon3/power1_cap`; 31.25 GiB host RAM; no inference server running (`pgrep -x llama-server` empty before every launch).
- Arch HIP runtime `libamdhip64.so.7.16.0-0000000` from the `rocm-10.1-arch-hip` package dir, linked by
  `.so.7` inside each engine folder (verified with `ldd libggml-hip.so` for both).
- Engines (HIP, gfx1100, `BUILD.txt` sha256 re-verified with `sha256sum`):

| Engine | Commit | Version | `llama-server` sha256 | `libggml-hip.so` sha256 |
|---|---|---|---|---|
| Avalon `qwen4-fixes-2026-12-05` + main to `fb78456b1` | `fb78456b19a0ab5f319b9a8d0ccd18b74b0b61f2` | 0.8.0-dev build 12437 | `c1a6d940e7e2bd31240ac55d89969d51bfea0ebd103a3e9e24cad140129e1ea6` | `b0e4024ca8f431347e262f822488f177c7cfa4b66878270e56cf2ea63a239648` |
| llama.cpp `b13029` | `abc7f6f2dc17821bcd755f9ce19daf3ebb56c7e1` | 1.1.1-dev build 13029 | `7794ba8d889be9afaac72ffcbdc8464602d7f7f3b809305a5c4bd407b05f4532` | `f9aba1bf88976d8624814a1ea29dc7e0cc0fb1eb6c6bfa3a24e81e137dbd374b` |

- Model `Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf`, sha256
  `8f6eca998b30c253110c9916abcdc6d3ce659e771036feed1d918c92e92beb6e`; n-gram table (file 2 of 2,
  `ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf`) sha256
  `537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e`. Both on the NVMe.
- One server at a time on 127.0.0.1:8080; every run under
  `systemd-inhibit --what=sleep:idle --mode=block`; launch detached with `setsid`, `/health` polled;
  context never above 262,144.

## Server command (identical for both arms)

```bash
systemd-inhibit --what=sleep:idle --mode=block --why="T1 engine screen <arm>" \
  env PHASES="probe calib sweep text coherence" CPT=3.4 \
  bash raw/run_arm.sh <arm> ~/engines/<build-dir> raw/
# the flag set it launches, for both engines, verbatim:
<llama-server> -m ~/models/Qwen4-35B-A3B-GSQ-RCO/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf \
  --host 127.0.0.1 --port 8080 -c 262144 -fa on -np 1 -ngl all -ctk q8_0 -ctv q8_0 \
  --spec-type draft-mtp --spec-draft-n-max 2 --temp 1.0 --top-k 20 --min-p 0.0
```

`raw/run_arm.sh` launches one server, records the desktop VRAM baseline, samples
`mem_info_vram_used` once a second with phase markers, and runs the phases. Only the first Avalon
session calibrates; b13029 and the repeat runs pass `DEPTHS="7144 26938 108414 209951"` because both arms
use the same tokenizer. Time to `/health`: Avalon sessions 1, 2, drift, spread 102 / 67 / 68 / 64 s;
b13029 13 s.

## Request body (S6)

`bench/depth_http.py` sends `reasoning_effort: "none"` and merges `--sampling` into the body, so the one
body used for the sweep, the text skim and the needles is:

```
--sampling '{"temperature":1.0,"top_p":0.95,"top_k":20,"min_p":0.0,"chat_template_kwargs":{"enable_thinking":false}}'
```

Probed with one short request per engine before the sweep (`raw/<arm>.probe.json`): **both engines return
HTTP 200 for both `reasoning_effort: "none"` (what `depth_http.py` sends) and `"off"`, with
`reasoning_chars: 0` and a correct answer.** No copy of `depth_http.py` was needed.

## Depth calibration

`raw/calib.py` tokenized the exact prompt `depth_http.py` builds and inverted tokens(chars) per target.
The docs corpus does **not** hold one chars/token ratio (3.110 chars/token in the first 24 K chars,
2.676 in the first 369 K, 2.755 in the first 714 K), so a single `--chars-per-token` cannot hit four
token targets — the depths were inverted instead and expressed at `--chars-per-token 3.4`:

| target prompt_tokens | `--depths` value | chars | measured prompt_tokens | error |
|---|---|---|---|---|
| 7,800 | 7,144 | 24,289 | 7,809 | +0.12% |
| 33,000 | 26,938 | 91,589 | 32,983 | -0.05% |
| 138,000 | 108,414 | 368,607 | 137,758 | -0.18% |
| 259,000 | 209,951 | 713,833 | 259,096 | +0.04% |

The sweep itself measured 7,832 / 33,006 / 137,781 / 259,119 tok (worst +0.41%); the largest prompt plus
256 generated tokens stays 2,769 below the 262,144 window. Coherence depths re-use the T0d smoke targets
(2,048 / 30,720 / 122,880 / 245,760 at 3.6 chars/token) so the needle table is comparable to the smokes.

## Client command (identical for both arms)

```bash
python3 bench/depth_http.py 8080 --depths 7144 26938 108414 209951 --gen 256 --repeats 2 \
  --timing-mode timings --label <arm> --out raw/<arm>.speed.jsonl \
  --chars-per-token 3.4 --sampling '<body above>'
```

## Results (tg / pp tok/s, median of 2; prompt_tokens in the header)

| Arm | 7.8K (7,832) | 33K (33,006) | 138K (137,781) | 259K (259,119) | VRAM peak / free | needles |
|---|---|---|---|---|---|---|
| Avalon, session 1 (as run) | 100.1 / 2,033 | 97.2 / 2,044 | 112.2 / 2,113 | 87.3 / 1,914 | 21,616 / 2,943 MiB | 4/4, 4/4, 4/4, 4/4 |
| Avalon, session 2 (repeat) | **116.0 / 2,625** | **111.7 / 2,471** | **112.7 / 2,252** | **108.9 / 2,186** | 21,795 / 2,764 MiB | (session 1) |
| llama.cpp b13029 | 78.9 / 2,494 | 77.5 / 2,260 | 48.7 / 1,352 | 35.3 / 924 | 23,980 / 579 MiB | 4/4, 4/4, 4/4, 4/4 |

Per rep (tg), same order:

- Avalon session 1: 95.3 / 104.9 · 117.5 / 76.9 · 111.5 / 113.0 · 105.1 / 69.5
- Avalon session 2: 112.3 / 119.7 · 111.6 / 111.7 · 120.0 / 105.4 · 102.1 / 115.8
- b13029: 77.0 / 80.8 · 76.0 / 78.9 · 49.3 / 48.2 · 36.0 / 34.7

All sweep reps reported `loops: 0` on both arms (`depth_http.py`'s repetition check), 16 of 16.

Avalon session 2 vs. b13029: decode **+47 / +44 / +131 / +208%**, prefill **+5 / +9 / +67 / +137%**.
Using the contaminated session-1 numbers instead, Avalon still leads b13029 by +27 / +25 / +130 / +147%.

Draft acceptance (`draft_n_accepted`/`draft_n` from the recorded `timings`; `depth_http.py` extracts only
the `mtp_*` keys, which neither build emits):

| prompt_tokens | Avalon | b13029 |
|---|---|---|
| 2,055 | 25/36 = 0.69 | 25/36 = 0.69 |
| 28,430 | 26/34 = 0.76 | 26/34 = 0.76 |
| 113,879 | 27/34 = 0.79 | 25/36 = 0.69 |
| 137,781 (text) | 123/263 = 0.47 | 122/264 = 0.46 |
| 228,322 | 23/37 = 0.62 | 24/36 = 0.67 |
| 259,119 (text) | 122/263 = 0.46 | 128/252 = 0.51 |

Acceptance is the same on both arms, so the 2.1x decode gap at 259K is per-step cost (b13029 takes ~3.2x
longer per verification step), not the drafter.

## Drift and noise control

- **Interference in Avalon session 1.** Both 7.8K reps, the 33K second rep and the 259K second rep are
  12–36% low, and prefill was 12–23% low at those depths, while the 138K depth was unaffected. The desktop VRAM baseline
  rose from 801 MiB to 1,639 MiB over the hour, so something else on the desktop was active; the cause
  was not isolated.
- **33K drift check** (protocol: Avalon again, 33K, 1 rep, new session, `raw/avalon-drift.*`): tg **111.4**
  (pp 2,284) vs 97.2 in session 1 and 111.7 in session 2 — the two Avalon sessions agree within 0.3%; the
  slow reps inside session 1 do not reproduce.
- **33K spread control** (4 reps, `raw/avalon-spread.*`): 117.15 / 117.35 / 111.87 / 117.67 → median
  **117.25** (pp 2,501), a 5% spread with no slow rep. Avalon's representative 33K decode is ~111–117.
- A-B-A order was kept: Avalon → b13029 → Avalon. b13029's reps never spread more than 5%.

## Coherence (S5)

Needle sets at 2,048 / 30,720 / 122,880 / 245,760 requested tokens (2,055 / 28,430 / 113,879 / 228,322
prompt tokens), 300 generated tokens, `finish_reason: stop`, `reasoning_chars: 0`: **both arms 4/4 at
every depth**, same correct codes (`raw/<arm>.needles.jsonl`, answers in `raw/full/`). On those prompts
decode was Avalon 141.1 / 149.2 / 121.3 / 104.1 vs b13029 103.6 / 100.1 / 64.9 / 46.2 tok/s, the same
ranking as the docs-continuation sweep.

Text skim: `depth_http.py` keeps no text, so the sweep's prompt was re-sent once per arm at 138K and 259K
(256 generated tokens, `raw/textcheck.py` -> `raw/<arm>.text.jsonl`, `raw/full/`): on-topic Markdown in all
six samples, `is_looping` false, no garbage. Needles came from `raw/coherence.py`. Both send the same body
and the same prompt construction as `depth_http.py`.

## VRAM (MiB, card-wide from `mem_info_vram_used`, desktop baseline before each launch)

| Session | baseline | peak | free at peak |
|---|---|---|---|
| Avalon 1 | 801 | 21,616 | 2,943 |
| Avalon 2 | 1,639 | 21,795 | 2,764 |
| Avalon drift | 1,693 | 21,868 | 2,691 |
| Avalon spread | 1,659 | 21,852 | 2,707 |
| b13029 | 1,243 | **23,980** | **579** |

b13029 peaks 2.1 GiB above Avalon and leaves 579 MiB free at 259K, matching T0d's 23.43 GiB / ≈0.55 GiB
free: its fit projection is ~2.4 GiB low. Avalon keeps ~2.7 GiB free, and the desktop baseline itself
moved 800–1,700 MiB between sessions, so a 262K profile on b13029 has no margin for a desktop app.

## Kill rule and verdict

S10: kill an arm that loses >10% decode at two depths or produces garbage.

- **b13029 loses >10% decode at all four depths** (-32/-31/-57/-68% vs. Avalon session 2; -21/-20/-57/-60%
  vs. session 1) and -5/-9/-40/-58% prefill. It is **killed**. Its worst case is not a margin question
  either: 35.3 tok/s at 259K is below Avalon's slowest sample anywhere (69.5).
- **Avalon `fb78456b1` stays** as the engine for stages 2–6. It produced no garbage and lost no depth.
  Even Avalon's worst rep at 33K (76.9) is within 2.5% of b13029's best (78.9), so the verdict does not
  depend on the contaminated session.
- Only one arm survives, so S10's "keep the top 1–2" is satisfied by a single engine.

## Notes (from the T0d smokes, checked against the logs)

- **Flag defaults that differ.** `--spec-draft-n-max` defaults to **4** in Avalon and **3** in b13029
  (both were run with `2`). `--cache-ram` defaults to 8192 MiB in both, but with 35.7 GiB of weights on
  31.3 GiB of RAM Avalon logs `prompt cache disabled` + `--cache-idle-slots requires --cache-ram,
  disabling`, while b13029 keeps `prompt cache is enabled, size limit: 8192 MiB` and spent the sweep
  evicting 2.4–4.3 GiB entries (`making room for prompt cache entry`). L5's summary says b13029 disabled
  its prompt cache; its own log and the T1 log say otherwise — Avalon is the arm that disables it.
  Everything else in the command overrides a default identically on both: `-c 0`, `-fa auto`, `-np auto`,
  `-ngl auto`, `-ctk/-ctv f16`, `--temp 0.80`, `--top-k 40`, `--min-p 0.05`, `--spec-type none`.
- **`reasoning_effort` on Avalon.** Without `chat_template_kwargs`, Avalon's template raises
  `Conflicting thinking settings: enable_thinking=true with reasoning_effort=off.` and the server answers
  HTTP 500; b13029 does not. `{"enable_thinking": false}` in the request body fixes it for both, and the
  sweep, text and needle requests all carry it.
- Avalon logs `common_speculative_impl_draft_mtp: variable draft length, up to 2 drafts`, confirming the
  MTP n=2 path; the model's card sampling (temp 1.0, top_p 0.95, top_k 20, reasoning effort
  `xhigh|high|low|off`) matches the body above.

## Files

- `raw/run_arm.sh` (session driver), `raw/probe.py`, `raw/calib.py`, `raw/textcheck.py`,
  `raw/coherence.py`, `raw/vram.py`.
- `raw/<arm>.speed.jsonl` (sweep; `avalon-drift.drift.jsonl` and `avalon-spread.speed.jsonl` are the two
  control runs), `<arm>.text.jsonl`, `<arm>.needles.jsonl`, `<arm>.probe.json`,
  `raw/calibration.json`, `raw/<arm>.session.txt` (baseline, command, phase results),
  `raw/<arm>.vram.txt` (1 Hz trace with phase markers), `raw/<arm>.server.log`, `raw/full/` (generated
  text). Server logs are complete; the only edit is the personal-path placeholder substitution described
  in [`results/INDEX.md`](../INDEX.md).
