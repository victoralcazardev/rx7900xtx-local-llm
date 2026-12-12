#!/usr/bin/env bash
# Install the Pi harness for the local server into $PI_LOCAL_DIR (default ~/.pi-local/agent). It ignores
# $PI_CODING_AGENT_DIR on purpose: inside another Pi session that points at the running harness.
# Extensions and theme files are refreshed (files you added there are kept); APPEND_SYSTEM.md, models.json,
# settings.json and keybindings.json are only written when absent (pass --force to overwrite them). Also writes a
# `pi-local` wrapper into ~/.local/bin unless one exists. Needs Pi (`pi` on PATH) and Node 22.18+.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)/agent
repo=$(cd "$src/../../.." && pwd)
dst=${PI_LOCAL_DIR:-$HOME/.pi-local/agent}
force=0; [ "${1:-}" = --force ] && force=1
mkdir -p "$dst"
for d in extensions themes; do mkdir -p "$dst/$d"; cp -r "$src/$d/." "$dst/$d/"; done
for f in APPEND_SYSTEM.md models.json settings.json keybindings.json; do
  if [ $force = 1 ] || [ ! -e "$dst/$f" ]; then cp "$src/$f" "$dst/$f"; echo "wrote $dst/$f"
  else echo "kept $dst/$f (compare with $src/$f, or rerun with --force)"; fi
done
bin=$HOME/.local/bin/pi-local
if [ ! -e "$bin" ]; then
  mkdir -p "$(dirname "$bin")"
  printf '#!/usr/bin/env bash\nexport PI_CODING_AGENT_DIR=%q RX7900_REPO=${RX7900_REPO:-%q}\nexec pi "$@"\n' "$dst" "$repo" >"$bin"
  chmod +x "$bin"; echo "wrote $bin"
fi
echo "installed into $dst; run: pi-local"
