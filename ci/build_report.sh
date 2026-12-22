#!/bin/bash
# Runs a command with its full output in a log file and prints only the lines that matter.
# Usage: ci/build_report.sh <log file> <command> [arguments...]
log="$1"
shift
"$@" > "$log" 2>&1
status=$?
grep -E "error:|warning: unre|Fatal error|\*\* (BUILD|TEST) |Executed [0-9]+ test" "$log" | sort -u | head -n 150
if [ "$status" -ne 0 ]; then
  echo "Exit code $status. Last lines of $log:"
  tail -n 25 "$log"
fi
exit "$status"
