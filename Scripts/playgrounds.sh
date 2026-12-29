#!/bin/bash
set -euo pipefail
base="$RUNNER_TEMP/Verseway-package"
out="$PWD/output"
verify="$PWD/Scripts/check_probe.py"
capture="$PWD/Scripts/screenshot.sh"
mkdir -p "$base" "$out"
python3 Scripts/package.py --out "$base"
unzip -q "$base/Verseway-iPad.zip" -d "$base"
cd "$base/Verseway.swiftpm"
xcodebuild -list -json >"$base/schemes.json"
cat "$base/schemes.json"
scheme=$(python3 - "$base/schemes.json" <<'PY'
import json,sys
data=json.load(open(sys.argv[1]))
schemes=next(d["schemes"] for d in data.values() if "schemes" in d)
print("Verseway" if "Verseway" in schemes else next(s for s in schemes if "Verseway" in s or "AppModule" in s))
PY
)
xcodebuild -scheme "$scheme" -destination 'generic/platform=iOS' -derivedDataPath "$base/derived" \
  -configuration Release CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build -quiet
python3 - "$base/derived/Build/Products/Release-iphoneos" <<'PY'
from pathlib import Path
import sys,plistlib
root=Path(sys.argv[1])
app=next(root.glob("*.app"))
p=plistlib.loads((app/"Info.plist").read_bytes())
for key in ("NSLocationWhenInUseUsageDescription","NSAppleMusicUsageDescription"):
    assert p.get(key), key
assert p.get("CFBundleIcons",{}).get("CFBundlePrimaryIcon"), "Missing app icon"
for name in ('Car.png','Covers.png','Traffic.m4a','Train.m4a','Umbrella.m4a','River.m4a','Rose.m4a'):
    assert any(app.rglob(name)), "Missing "+name
print("Swift Playgrounds app product validated", app.name)
PY
tablet=$(xcrun simctl list devices available --json | python3 -c '
import json,sys
group=json.load(sys.stdin)["devices"]
print(next(d["udid"] for k in sorted(group,reverse=True) if ".iOS-" in k for d in group[k] if d["name"].startswith("iPad") and d["isAvailable"]))
')
xcrun simctl boot "$tablet" || true
trap 'xcrun simctl shutdown "$tablet" || true' EXIT
xcodebuild -scheme "$scheme" -destination "id=$tablet" -derivedDataPath "$base/derived" -configuration Debug build -quiet
xcrun simctl bootstatus "$tablet" -b
product=$(find "$base/derived/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' -print -quit)
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$product/Info.plist")
xcrun simctl install "$tablet" "$product"
xcrun simctl status_bar "$tablet" override --time '17:20' --dataNetwork wifi --wifiBars 3 --batteryState charged --batteryLevel 100 || true
xcrun simctl launch "$tablet" "$bundle" -sampleTrip -AppleLanguages '(en)' -AppleLocale en_AU -guidance NO
sandbox=$(xcrun simctl get_app_container "$tablet" "$bundle" data)
for n in $(seq 1 60); do
  if test -f "$sandbox/Documents/Probe.txt"; then break; fi
  sleep 1
done
test -s "$sandbox/Documents/Probe.txt"
cp "$sandbox/Documents/Probe.txt" "$out/iPad-Playground-Check.txt"
cat "$out/iPad-Playground-Check.txt"
bash "$capture" "$tablet" "$out/iPad-MapKit.png"
xcrun simctl launch --terminate-running-process "$tablet" "$bundle" -visualCheck -AppleLanguages '(en)' -AppleLocale en_AU
bash "$capture" "$tablet" "$out/iPad-Playground.png"
python3 "$verify" "$out/iPad-Playground-Check.txt"
