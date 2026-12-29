#!/bin/bash
# Optional silent Simulator capture of the same app. Only Debug builds contain the tour.
set -euo pipefail
id="$1"
app="$2"
out="$3"
xcrun simctl install "$id" "$app"
xcrun simctl launch --terminate-running-process "$id" app.verseway.ios -demoCapture -AppleLanguages '(en)' -AppleLocale en_AU -guidance NO
sleep 2
xcrun simctl io "$id" recordVideo --codec=h264 --force "$out" > "$RUNNER_TEMP/verseway-video.log" 2>&1 &
capture_pid=$!
sleep 42
if kill -0 "$capture_pid" 2>/dev/null; then
  kill -INT "$capture_pid"
  wait "$capture_pid" || true
fi
cat "$RUNNER_TEMP/verseway-video.log"
xcrun simctl terminate "$id" app.verseway.ios || true
test -s "$out"
