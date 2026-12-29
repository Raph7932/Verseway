#!/bin/bash
# Optional silent Simulator capture of the same app. Only Debug builds contain the tour.
set -euo pipefail
id="$1"
app="$2"
out="$3"
xcrun simctl install "$id" "$app"
xcrun simctl launch --terminate-running-process "$id" app.verseway.ios -demoCapture -AppleLanguages '(en)' -AppleLocale en_AU -guidance NO
sandbox=$(xcrun simctl get_app_container "$id" app.verseway.ios data)
cues="$sandbox/Documents/Cues.txt"
for n in $(seq 1 75); do
  if test -s "$cues"; then break; fi
  sleep 1
done
test -s "$cues"
python3 -c 'import time; print(time.time())' > "$(dirname "$out")/CaptureStart.txt"
xcrun simctl io "$id" recordVideo --codec=h264 --force "$out" > "$RUNNER_TEMP/verseway-video.log" 2>&1 &
capture_pid=$!
sleep 1
touch "$sandbox/Documents/BeginCapture"
for n in $(seq 1 82); do
  if grep -q " done " "$cues"; then break; fi
  sleep 1
done
cp "$cues" "$(dirname "$out")/Cues.txt"
cat "$cues"
if kill -0 "$capture_pid" 2>/dev/null; then
  kill -INT "$capture_pid"
  wait "$capture_pid" || true
fi
cat "$RUNNER_TEMP/verseway-video.log"
xcrun simctl terminate "$id" app.verseway.ios || true
test -s "$out"
grep -q " done " "$cues"
