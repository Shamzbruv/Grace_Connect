#!/bin/bash
# Hosted, disposable simulators only. Never launch the live application target.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "$RUNNER_ENVIRONMENT" == github-hosted ]]
temp="$RUNNER_TEMP"
flutter build ios --simulator --debug --config-only --no-pub --target=tool/apple/capture.dart
(cd ios && pod install --deployment)
opts=(-workspace ios/Runner.xcworkspace -scheme Runner -configuration Debug -sdk iphonesimulator
      -derivedDataPath "$temp/Sim" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
      GC_COMPILE_ONLY=YES ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" FLUTTER_TARGET=tool/apple/capture.dart
      FLUTTER_BUILD_NUMBER=46 FLUTTER_BUILD_NAME=2.0.4 COMPILER_INDEX_STORE_ENABLE=NO)
xcodebuild "${opts[@]}" -destination 'generic/platform=iOS Simulator' build-for-testing >"$temp/sim-build.log" 2>&1 || {
  grep -Ei 'error:|^Error|^Failed|Exception:|FAILED' "$temp/sim-build.log" | cut -c1-220 | tail -30
  exit 1
}
app="$temp/Sim/Build/Products/Debug-iphonesimulator/Runner.app"
python3 tool/apple/verify.py --app "$app" --compile-only
test -s "$app/PlugIns/RunnerTests.xctest/GraceConnect.storekit"
mkdir -p "$temp/screens"
xcrun simctl list -j devices available >"$temp/devices.json"
for device in 'iPhone 17 Pro Max' 'iPad Pro 13-inch (M5)';do
  udid=$(python3 - "$temp/devices.json" "$device" <<'PY'
import sys,json
devices=json.load(open(sys.argv[1]))['devices']
print(next(d['udid'] for key in sorted(devices,reverse=True) if '.iOS-26-' in key
           for d in devices[key] if d['name']==sys.argv[2] and d['isAvailable']))
PY
)
  echo "Checking $device"
  xcrun simctl bootstatus "$udid" -b >"$temp/boot.log"
  xcrun simctl install "$udid" "$app"
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
  dir="$(xcrun simctl get_app_container "$udid" love.graceconnect data)/tmp"
  for scene in studio reading;do
    if [[ "$scene" == reading ]]; then xcrun simctl ui "$udid" appearance dark;fi
    SIMCTL_CHILD_GC_SCENE="$scene" xcrun simctl launch --terminate-running-process --stderr="$temp/err" "$udid" love.graceconnect
    for _ in {1..90}; do
      if [[ "$(cat "$dir/grace-review-ready" 2>/dev/null || true)" == "$scene" ]];then break;fi
      sleep 1
    done
    sleep 5
    if [[ -s "$dir/grace-review-error" || "$(cat "$dir/grace-review-ready" 2>/dev/null || true)" != "$scene" ]];then
      echo "Frame failed for $scene"
      grep -Ei 'FlutterError|overflowed by|exception caught|fatal error|StateError' "$temp/err" |cut -c1-144 |tail -6 || true
      exit 1
    fi
    xcrun simctl io "$udid" screenshot "$temp/screens/${device%% *}-$scene.png"
  done
  xcrun simctl terminate "$udid" love.graceconnect
  if [[ "$device" == iPad* ]]; then
    xcodebuild "${opts[@]}" -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO test-without-building >"$temp/tests.log" 2>&1 || {
      grep -E 'error:|failed|FAILED|Test Case' "$temp/tests.log" |cut -c1-245|tail -17
      exit 1
    }
    grep -E 'Test Case|Executed .* tests|TEST SUCCEEDED' "$temp/tests.log" |tail -10
  fi
  xcrun simctl shutdown "$udid"
done
