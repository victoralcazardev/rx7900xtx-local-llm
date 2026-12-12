#!/usr/bin/env bash
# pi-local's local-server extension (harness/pi/agent/extensions/local-server/core.ts): which baseUrls qualify,
# /health ok => no start, down => `launcher --dry-run` then `launcher --background`, VRAM warning => refusal,
# timeout => error message, a stub launcher script end to end. Offline; never starts the real server.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cat >"$t/stub-ia" <<'STUB'
#!/bin/sh
echo "$@" >>"$STUB_LOG"
case "$1" in
  --dry-run) echo "${STUB_DRY:-VRAM: 20000 MiB free}"; exit "${STUB_DRY_RC:-0}";;
  --background) echo "started pid 1"; sleep 30 & exit 0;;  # the grandchild keeps stderr open, like launch.py's gpu_watch
esac
STUB
chmod +x "$t/stub-ia"
cat >"$t/t.mjs" <<'JS'
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
const { classifyHealth, ensureServer, isLocalServerUrl } = await import("file://" + process.env.CORE);

for (const u of ["http://127.0.0.1:8080/v1", "http://localhost:8080/v1", "http://127.0.0.1:8080"]) assert.equal(isLocalServerUrl(u), true, u);
for (const u of ["http://127.0.0.1:8081/v1", "http://example.com:8080/v1", "https://api.openai.com/v1", "http://192.168.1.5:8080", "not a url", undefined, null, 8080]) assert.equal(isLocalServerUrl(u), false, String(u));
assert.equal(classifyHealth(200), "ok");
assert.equal(classifyHealth(503), "loading");
assert.equal(classifyHealth(500), "down");
assert.equal(classifyHealth(null), "down");

function mk({ healths, dry = { code: 0, out: "VRAM: 20000 MiB free" }, bg = { code: 0, out: "started" } }) {
  let t = 0, i = 0;
  const calls = [], events = [];
  return {
    calls, events,
    d: {
      health: async () => healths[Math.min(i++, healths.length - 1)],
      run: async (args, detached) => { calls.push(args.join(" ") + (detached ? " detached" : "")); return args[0] === "--dry-run" ? dry : bg; },
      sleep: async (ms) => { t += ms; },
      now: () => t,
      startReaper: () => events.push("reaper"),
      log: () => {},
      progress: (m) => events.push("progress"),
    },
  };
}

// up: one probe, nothing run
let m = mk({ healths: ["ok"] });
assert.deepEqual(await ensureServer(m.d, 5000), { state: "up" });
assert.deepEqual(m.calls, []);
// down -> start -> healthy: dry-run, background (detached), reaper
m = mk({ healths: ["down", "down", "loading", "ok"] });
assert.deepEqual(await ensureServer(m.d, 5000), { state: "started" });
assert.deepEqual(m.calls, ["--dry-run", "--background detached"]);
assert.deepEqual(m.events, ["progress", "reaper"]);
// VRAM warning: refuse, no start
m = mk({ healths: ["down"], dry: { code: 0, out: "WARNING: less than 20 GiB free\nVRAM: 3000 MiB free" } });
let r = await ensureServer(m.d, 5000);
assert.equal(r.state, "error"); assert.match(r.message, /GPU busy.*VRAM: 3000 MiB free/);
assert.deepEqual(m.calls, ["--dry-run"]);
// dry-run failure
m = mk({ healths: ["down"], dry: { code: 2, out: "boom" } });
r = await ensureServer(m.d, 5000);
assert.equal(r.state, "error"); assert.match(r.message, /launcher --dry-run failed: boom/);
// background failure vs "already running" (no reaper: not launched by us)
m = mk({ healths: ["down"], bg: { code: 1, out: "nope" } });
r = await ensureServer(m.d, 5000);
assert.equal(r.state, "error"); assert.match(r.message, /launcher --background failed: nope/);
m = mk({ healths: ["down", "down", "ok"], bg: { code: 1, out: "llama-server already running" } });
assert.deepEqual(await ensureServer(m.d, 5000), { state: "started" });
assert.ok(!m.events.includes("reaper"));
// timeout
m = mk({ healths: ["down", "loading"] });
r = await ensureServer(m.d, 3000);
assert.equal(r.state, "error"); assert.match(r.message, /not healthy after 3s/);
assert.ok(!m.events.includes("reaper"));

// stub launcher script end to end (real child processes, fake server health)
const { makeRun } = await import("file://" + process.env.CORE);
const run = makeRun(spawn, [process.env.STUB]);
const t0 = Date.now();
m = mk({ healths: ["down", "ok"] }); m.d.run = run;
assert.deepEqual(await ensureServer(m.d, 5000), { state: "started" });
assert.ok(Date.now() - t0 < 10000, "--background returns when the launcher exits, not when its grandchild closes the pipe");
process.env.STUB_DRY = "WARNING: less than 20 GiB free";
m = mk({ healths: ["down"] }); m.d.run = run;
assert.equal((await ensureServer(m.d, 5000)).state, "error");
console.log("OK"); process.exit(0); // the stub's grandchild still holds a pipe
JS
log=$t/ia.log; : >"$log"
out=$(CORE="$repo/harness/pi/agent/extensions/local-server/core.ts" STUB="$t/stub-ia" STUB_LOG="$log" node "$t/t.mjs" 2>&1) || { echo "FAIL"; echo "$out" | tail -25; exit 1; }
[ "$(tr '\n' '|' <"$log")" = "--dry-run|--background|--dry-run|" ] || { echo "FAIL: stub launcher calls: $(cat "$log")"; exit 1; }
echo "OK pi-local local server"
