#!/bin/bash
set -euo pipefail
export NSUnbufferedIO=YES
base="$RUNNER_TEMP/Verseway-ui"
mkdir -p "$base" output/screens
args=(-project Verseway.xcodeproj -scheme Verseway -configuration Debug -derivedDataPath "$base/build" -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1)
xcrun simctl list devices available --json > "$base/devices.json"
select_device() {
  python3 - "$base/devices.json" "$1" <<'PY'
import json,sys
devices=json.load(open(sys.argv[1]))["devices"]
for runtime in sorted(devices, reverse=True):
    if ".iOS-" not in runtime: continue
    for name in sys.argv[2].split("|"):
        matches=[d for d in devices[runtime] if d["name"].startswith(name) and d["isAvailable"]]
        if matches:
            print(matches[0]["udid"])
            raise SystemExit
raise SystemExit("No matching device")
PY
}
phone=$(select_device 'iPhone 17 Pro|iPhone 16 Pro|iPhone')
pad=$(select_device 'iPad Pro 11|iPad Air 11|iPad')
echo "Selected iPhone $phone and iPad $pad"
xcrun simctl boot "$phone" || true
xcodebuild "${args[@]}" build-for-testing -destination "id=$phone" -quiet
result=0
run_tests() {
  local id="$1" family="$2"
  local report="$base/$family.xcresult"
  shift 2
  xcrun simctl bootstatus "$id" -b
  xcrun simctl status_bar "$id" override --time '17:20' --dataNetwork wifi --wifiBars 3 --cellularBars 4 --batteryState charged --batteryLevel 100 || true
  xcodebuild "${args[@]}" test-without-building -destination "id=$id" -resultBundlePath "$report" "$@" || result=1
  if [ -d "$report" ]; then
    xcrun xcresulttool export attachments --path "$report" --output-path "$base/$family-images" || true
    python3 - "$base/$family-images" "$family" <<'PY'
import json,sys,shutil,pathlib,re
root=pathlib.Path(sys.argv[1])
if not (root/'manifest.json').exists(): raise SystemExit(0)
for group in json.loads((root/'manifest.json').read_text()):
    for item in group.get('attachments',[]):
        src=root/item['exportedFileName']
        if src.suffix.lower() not in ('.png','.jpeg','.jpg'):continue
        name=item['suggestedHumanReadableName']
        m=re.search(r'(iPhone|iPad)-(\d\d-[a-zA-Z]+)',name)
        if m:
            name=sys.argv[2]+'-'+m[2]+src.suffix.lower()
        elif 'Failure' in name: name=sys.argv[2]+'-Failure-'+src.name
        else: continue
        shutil.copyfile(src,pathlib.Path('output/screens')/name)
        print('Screenshot',name)
PY
  fi
  xcrun simctl shutdown "$id" || true
}
run_tests "$phone" iPhone
run_tests "$pad" iPad -only-testing:VersewayUITests/VersewayUITests/testDrive \
  -only-testing:VersewayUITests/VersewayUITests/testLandscape \
  -only-testing:VersewayUITests/VersewayUITests/testMemoryPlayback \
  -only-testing:VersewayUITests/VersewayUITests/testSongBoundary
exit "$result"
