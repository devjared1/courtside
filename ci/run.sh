#!/bin/bash
# Runs a command and, if it fails, puts its errors in the run's summary page as an annotation,
# so nobody has to dig through thousands of lines of Xcode output.
#
#   ci/run.sh <title> <command> [argument ...]
set -uo pipefail

title="$1"
shift
log="$(mktemp)"
"$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}

if [ "$status" -ne 0 ]; then
  errors=$(grep -E '(error|failed|Fatal)[: ]' "$log" | grep -v IDELaunchParametersSnapshot | sed "s|$PWD/||g" | sort -u | head -n 40)
  [ -n "$errors" ] || errors=$(tail -n 25 "$log")
  errors=${errors//'%'/'%25'}
  errors=${errors//$'\r'/}
  errors=${errors//$'\n'/'%0A'}
  echo "::error title=$title::$errors"
fi
exit "$status"
