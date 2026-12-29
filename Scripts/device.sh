#!/bin/bash
set -euo pipefail
mkdir -p output
base="$RUNNER_TEMP/Verseway-device"
args=(-project Verseway.xcodeproj -scheme Verseway -configuration Release -derivedDataPath "$base" -destination 'generic/platform=iOS')
plutil -lint Supporting/Info.plist Verseway/PrivacyInfo.xcprivacy
xcodebuild "${args[@]}" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build -quiet
app="$base/Build/Products/Release-iphoneos/Verseway.app"
test -s "$app/Verseway"
lipo -verify_arch arm64 "$app/Verseway"
mkdir -p "$base/Payload"
ditto "$app" "$base/Payload/Verseway.app"
(cd "$base" && /usr/bin/zip -qr Verseway.ipa Payload)
cp "$base/Verseway.ipa" output/
python3 Scripts/verify_ipa.py output/Verseway.ipa
shasum -a 256 output/Verseway.ipa
unzip -l output/Verseway.ipa
