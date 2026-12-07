# SOP: official GitHub releases and surface sync

Mandatory after **every official release** (new default model or engine) and **every push to `main`
that changes what the README shows**: the setups table, the "Tested setup" engines, the "Credits"
table, a headline number, or the model list. Skip it only for changes that touch none of those.

The repository's public surfaces drift from the docs unless they are checked together. One setup is
the launcher default (`qwen4-sc117-avalon` / `262k`, [`STATUS.md`](../STATUS.md)); it is listed
first where its owner does, and every other configured setup sits unranked beside it. Never present
an older model as current.

## Surfaces and their owner

| Surface | Must match | Check |
|---|---|---|
| README "Setups", "Tested setup" | `docs/STATUS.md`, plus the owner doc of each setup row | Compare line by line; default first, other setups unranked |
| README "Credits" | Engines, ports, quants and models actually in use (`docs/ENGINES.md`, `docs/models/*.md`, `docs/SOURCES*.md`) | Every row still used, every new upstream source added |
| Repo description (About) | README "Setups" (speed, engine, power) | `gh repo view --json description --jq .description` |
| Repo topics | Hardware, engines, models and techniques actually used | `gh repo view --json repositoryTopics` |
| Latest release | Engine binary release of the default setup in `STATUS.md` and `docs/ENGINES.md` | `gh release list -L 5` |
| Repo snapshot release | Clean `main` tag `vYYYY.MM.DD` (`--latest=false`) when the default model/engine changes | `gh release view vYYYY.MM.DD` |
| `CHANGELOG.md` | One line per user-visible change | `git log --oneline` since the last entry |

## Official release checklist (new default model and/or engine)

Run this end to end whenever a new default model or engine passes the adoption gates
([`optimize-setup.md`](optimize-setup.md)) and lands on `main`:

1. **Pre-release gate on clean `main`:**
   - All measurement evidence is committed under `results/<YYYYMMDD>-*/` and linked from
     `results/INDEX.md`, `docs/models/*.md`, `docs/ENGINES.md`, `docs/DECISIONS.md`, `docs/STATUS.md`,
     `README.md`, and `CHANGELOG.md`.
   - Word budgets pass (`STYLE.md` §8: `README.md` ≤ 1,000, `AGENTS.md` ≤ 900, `docs/STATUS.md` ≤ 1,000,
     `docs/TRIED.md` ≤ 1,200):
     ```bash
     wc -w README.md AGENTS.md docs/STATUS.md docs/TRIED.md
     ```
   - Smoke test and all automated checks pass, and `git status --short` is empty:
     ```bash
     python3 scripts/smoke.py <default-alias>
     python3 scripts/check-sync.py
     python3 scripts/check-repo.py
     python3 -m unittest discover -s tests
     ```
   - Push `main` and confirm CI is green (`gh run list -L 3`).

2. **Publish the default engine binary release (`Latest`):**
   - Assemble and verify the archive per [`update-engine.md#publish-a-release`](update-engine.md#publish-a-release):
     binaries + shared libs + `LICENSE` + `engine-patches/` + `BUILD.txt` (commit, toolchain, flags,
     check counts, SHA-256 of main libraries).
   - Confirm no ROCm runtime, no weights, and no personal `$HOME` paths are inside:
     ```bash
     readelf -d <engine>/libggml-hip.so | grep -E 'RPATH|RUNPATH'
     strings <engine>/llama-server | grep -m1 "$HOME"
     tar -tzf <archive.tar.gz>
     sha256sum <archive.tar.gz>
     ```
   - Create the engine release, mark it `Latest`, and un-mark the previous default engine release:
     ```bash
     gh release create <engine>-<ref>-rocm<ver>-gfx1100 <archive.tar.gz> \
       --title "Engine: <engine> <ref> (ROCm <ver>, gfx1100)" \
       --notes-file <notes.md> --latest
     gh release edit <previous-engine-tag> --latest=false
     ```
   - Verify the uploaded asset by downloading it and checking its SHA-256, then record the tag,
     asset name and SHA-256 in `docs/ENGINES.md` and `CHANGELOG.md`.

3. **Publish the repository snapshot release (`vYYYY.MM.DD`):**
   - Tag the verified `main` commit (after recording the engine release link/SHA-256 in
     `docs/ENGINES.md` and pushing) with `--latest=false` so the default engine remains `Latest`:
     ```bash
     gh release create vYYYY.MM.DD --target main --latest=false \
       --title "Repository snapshot YYYY-MM-DD — <model> on <engine>" \
       --notes-file <snapshot-notes.md>
     ```
   - Snapshot notes state: commit SHA, new default model + quant + engine, headline numbers from
     `docs/STATUS.md`, verification check counts, and pinned links to `README.md` and `docs/STATUS.md`
     at the tag. No engine binaries attached.

4. **Sync GitHub surfaces** (procedure below).

## Surface sync procedure

1. Read the README "Setups", "Tested setup" and "Credits" tables and the `docs/STATUS.md` numbers.
   They are the source.
2. Rewrite the About text so every number in it appears in those tables, listing the default first
   and other setups unranked. Pattern: `262K-context local LLMs on one RX 7900 XTX (gfx1100, 272 W):
   <default model> on <engine> (<headline numbers>); <other setups>. Configs, launcher, benchmarks.`
   GitHub caps the description at 350 characters:
   ```bash
   gh repo edit --description "<text>"
   ```
3. Refresh repo topics if a new engine, model family or quant method became active:
   ```bash
   gh repo edit --add-topic <topic> --remove-topic <retired-topic>
   ```
4. Update the README "Credits" table: add a row for every engine, port, quant or model in use, keep
   still-used rows, and verify each link against `docs/ENGINES.md`, `docs/models/*.md` and
   `docs/SOURCES*.md`. No attribution the docs do not support.
5. Confirm `Latest` points to the default setup's engine (`gh release list -L 5`).
6. Upstream contributions are recorded in `CHANGELOG.md` only, not in the README.
7. Run `python3 scripts/check-repo.py` and `python3 -m unittest discover -s tests`, and commit any
   README/ENGINES/CHANGELOG updates.

## Known stale-number traps

- Recall: the About text once kept `60/60` after the pooled total became `68/68`
  ([`depth.md`](../measurements/depth.md)). Always use the pooled total from the row's owner doc.
- Rounded speeds: round the README range (`22.5-33.2`) outward-neutral (`23-33`), never reuse an
  older run's value.
- Keep non-default setups unranked: list the launcher default first (matching `STATUS.md`), and
  present rollback or alternative setups side by side without ranking them.
