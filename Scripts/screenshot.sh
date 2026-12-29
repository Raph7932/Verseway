#!/bin/bash
# Wait for a real window. A large solid launch screen can exceed 100 KB at iPad resolution.
set -euo pipefail
id="$1"
destination="$2"
small="$RUNNER_TEMP/verseway-sample.jpg"
for n in $(seq 1 24); do
  sleep 3
  xcrun simctl io "$id" screenshot "$destination"
  sips --resampleHeightWidthMax 480 -s format jpeg -s formatOptions 86 "$destination" --out "$small" >/dev/null
  if test "$(stat -f%z "$small")" -gt 8000; then
    sleep 2
    xcrun simctl io "$id" screenshot "$destination"
    echo "Map capture $destination"
    exit 0
  fi
done
echo "Simulator never displayed a detailed frame for $destination."
exit 1
