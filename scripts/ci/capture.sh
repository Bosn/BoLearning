#!/bin/bash
# Launch the debug build against a fictional library and capture what it shows.
set -uo pipefail
cd "$(dirname "$0")/../.."
out="${1:?output directory}"
mkdir -p "$out"
work="$(mktemp -d)"
python3 scripts/ci/demo_library.py "$work"
# The hosted runner starts at 1024x768. A larger mode shows the layout a learner sees on a laptop.
if brew install displayplacer >/dev/null 2>&1; then
  screen="$(displayplacer list | awk '/Persistent screen id:/ {print $4; exit}')"
  displayplacer "id:$screen res:1920x1080 hz:60 color_depth:7 scaling:off origin:(0,0) degree:0" || true
fi
binary="$(swift build --show-bin-path)/BoLearn"
defaults write BoLearn uiLanguage "${BOLEARN_CAPTURE_LANGUAGE:-en}"
defaults write BoLearn appearance light
BOLEARN_WORKSPACE="$work" BOLEARN_TOUR="$out" "$binary" >"$out/app.log" 2>&1 &
pid=$!
started=$SECONDS
# A debug build runs the screenshot tour (Sources/BoLearn/App/SnapshotTour.swift) and exits when it is complete.
for _ in $(seq 1 300); do
  kill -0 "$pid" 2>/dev/null || break
  sleep 1
  if [ ! -e "$out/tour-started" ] && [ $((SECONDS - started)) -ge 10 ]; then break; fi
done
if kill -0 "$pid" 2>/dev/null; then
  screencapture -x "$out/window.png" || echo "screencapture failed"
  kill "$pid" 2>/dev/null || true
fi
wait "$pid" 2>/dev/null || true
tail -n 20 "$out/app.log"
ls -la "$out"
