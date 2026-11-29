#!/usr/bin/env bash
# Run every arm of the round in order, one server at a time; each arm's failure is logged and skipped.
R=$(cd "$(dirname "$0")" && pwd)
for arm in "$@"; do
  echo "$(date +%T) >>> $arm"
  "$R/run.sh" "$arm" || echo "$(date +%T) !!! $arm failed rc=$?"
done
echo "$(date +%T) QUEUE-DONE"
