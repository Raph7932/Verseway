#!/bin/bash
set -euo pipefail
base="$RUNNER_TEMP/Verseway-package"
mkdir -p "$base"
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
for name in ('Car.png','Covers.png','Traffic.m4a','Train.m4a','Umbrella.m4a','River.m4a','Rose.m4a'):
    assert any(app.rglob(name)), "Missing "+name
print("Swift Playgrounds app product validated", app.name)
PY
