#!/usr/bin/env bash
# Pi harness config and installer: per-model anti-loop sampling and reasoning budget, thinking levels the
# Qwen4 template accepts, and install.sh writing only into a throwaway home (never $PI_CODING_AGENT_DIR).
set -uo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd); a=$repo/harness/pi/agent
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail=0
check() { "$@" || { echo "FAIL: $*"; fail=1; }; }
check jq -e '[.providers[].models[]] | length > 0 and all(.samplingParams.presence_penalty == 0 and .samplingParams.min_p == 0.05 and .compat.thinkingTokenBudgetField == "thinking_budget_tokens" and .compat.thinkingFormat == "chat-template" and .compat.chatTemplateKwargs.reasoning_effort["$var"] == "thinking.effort" and .thinkingLevelMap.medium == null)' "$a/models.json"
check jq -e '.thinkingBudgets.high == 8192 and .thinkingBudgets.low == 2048 and .skills == [] and (.packages == null)' "$a/settings.json"
# installer: fresh home gets everything; a second run keeps edited settings; a decoy agent dir stays untouched
mkdir -p "$t/decoy"; : >"$t/decoy/sentinel"
check env HOME="$t/h" PI_CODING_AGENT_DIR="$t/decoy" bash "$repo/harness/pi/install.sh" >/dev/null
check test -f "$t/h/.pi-local/agent/extensions/thinking-loop.ts" -a -f "$t/h/.pi-local/agent/settings.json" -a -x "$t/h/.local/bin/pi-local"
check test "$(ls -A "$t/decoy")" = sentinel
echo '{"mine":1}' >"$t/h/.pi-local/agent/settings.json"
echo mine >"$t/h/.pi-local/agent/extensions/mine.ts"; echo mine >"$t/h/.pi-local/agent/APPEND_SYSTEM.md"
check env HOME="$t/h" bash "$repo/harness/pi/install.sh" >/dev/null
check grep -q mine "$t/h/.pi-local/agent/settings.json"
check test -f "$t/h/.pi-local/agent/extensions/mine.ts"  # the user's own extension survives a refresh
check grep -qx mine "$t/h/.pi-local/agent/APPEND_SYSTEM.md"
[ $fail -eq 0 ] && echo "OK pi harness config"
exit $fail
