#!/bin/bash
set -euo pipefail
base="$RUNNER_TEMP/Verseway-showcase"
mkdir -p "$base" output
phone=$(xcrun simctl list devices available --json | python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
print(next(d["udid"] for k in sorted(devices,reverse=True) if ".iOS-" in k for d in devices[k] if d["name"].startswith("iPhone") and "Max" not in d["name"] and d["isAvailable"]))
')
xcrun simctl boot "$phone" || true
xcodebuild -project Verseway.xcodeproj -scheme Verseway -configuration Debug \
  -derivedDataPath "$base" -destination "id=$phone" build -quiet
xcrun simctl bootstatus "$phone" -b
trap 'xcrun simctl shutdown "$phone" || true' EXIT
app="$base/Build/Products/Debug-iphonesimulator/Verseway.app"
xcrun simctl status_bar "$phone" override --time '17:20' --dataNetwork wifi --wifiBars 3 --cellularBars 4 --batteryState charged --batteryLevel 100 || true
bash Scripts/tour.sh "$phone" "$app" "$PWD/output/Verseway-tour.mov"
xcrun simctl ui "$phone" appearance dark
xcrun simctl launch --terminate-running-process "$phone" app.verseway.ios -visualCheck -AppleLanguages '(en)' -AppleLocale en_AU
sleep 5
xcrun simctl io "$phone" screenshot output/Dark.png
xcrun simctl ui "$phone" appearance light
xcrun simctl launch --terminate-running-process "$phone" app.verseway.ios -sampleTrip -AppleLanguages '(en)' -AppleLocale en_AU
sandbox=$(xcrun simctl get_app_container "$phone" app.verseway.ios data)
for n in $(seq 1 60); do
  if test -f "$sandbox/Documents/Probe.txt"; then break; fi
  sleep 1
done
if test -s "$sandbox/Documents/Probe.txt"; then
  cat "$sandbox/Documents/Probe.txt"
  cp "$sandbox/Documents/Probe.txt" output/
  sleep 4
  xcrun simctl io "$phone" screenshot output/Sample.png
  python3 Scripts/check_probe.py output/Probe.txt
else
  echo "No probe report"
  exit 1
fi
