#!/bin/bash
# Build once, keep the full log, and print each compiler error a single time.
set -uo pipefail
cd "$(dirname "$0")/../.."
log="${1:-build.log}"
swift build -Xswiftc -continue-building-after-errors >"$log" 2>&1
status=$?
grep -E "(error|fatal error):" "$log" | sed -E "s#^$PWD/##" | sort -u | head -n 300
tail -n 4 "$log"
exit "$status"
