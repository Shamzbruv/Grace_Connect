#!/bin/bash
# Hosted, disposable simulators only. Never launch the live application target.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "$RUNNER_ENVIRONMENT" == github-hosted ]]
temp="$RUNNER_TEMP"
flutter build ios --simulator --debug --config-only --no-pub --target=tool/apple/capture.dart
(cd ios && pod install --deployment)
opts=(-workspace ios/Runner.xcworkspace -scheme Runner -configuration Debug -sdk iphonesimulator
      -derivedDataPath "$temp/Sim" CODE_SIGN_IDENTITY=-
      GC_COMPILE_ONLY=YES ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" FLUTTER_TARGET=tool/apple/capture.dart
      FLUTTER_BUILD_NUMBER=46 FLUTTER_BUILD_NAME=2.0.4 COMPILER_INDEX_STORE_ENABLE=NO)
xcodebuild "${opts[@]}" -destination 'generic/platform=iOS Simulator' build-for-testing >"$temp/sim-build.log" 2>&1 || {
  grep -Ei 'error:|^Error|^Failed|Exception:|FAILED' "$temp/sim-build.log" | cut -c1-220 | tail -30
  exit 1
}
app="$temp/Sim/Build/Products/Debug-iphonesimulator/Runner.app"
python3 tool/apple/verify.py --app "$app" --compile-only
test -s "$app/PlugIns/RunnerTests.xctest/GraceConnect.storekit"
# Fail closed if Flutter selected the real application instead of the isolated entry point.
LC_ALL=C grep -aq 'love.graceconnect/simulator' "$app/Frameworks/App.framework/flutter_assets/kernel_blob.bin"
# A C preprocessor definition alone does not enable Swift's DEBUG build.
LC_ALL=C grep -aq 'love.graceconnect/simulator' "$app/Runner" || LC_ALL=C grep -aq 'love.graceconnect/simulator' "$app/Runner.debug.dylib"
mkdir -p "$temp/screens"
xcrun simctl list -j devices available >"$temp/devices.json"
result=0
# Exercise the affected runtime directly. Empty products must fail (FB22237318).
# This selects the test runtime only. Release keeps the current SDK.
for device in 'iPhone 17 Pro Max' 'iPad Pro 13-inch (M5)';do
  udid=$(python3 - "$temp/devices.json" "$device" <<'PY'
import sys,json,os
devices=json.load(open(sys.argv[1]))['devices']
print(next(d['udid'] for key in sorted(devices,reverse=True) if key.endswith('.iOS-'+os.environ['GC_RUNTIME'].replace('.','-'))
           for d in devices[key] if d['name']==sys.argv[2] and d['isAvailable']))
PY
)
  echo "Checking $device on iOS $GC_RUNTIME"
  xcrun simctl bootstatus "$udid" -b >"$temp/boot.log"
  xcrun simctl install "$udid" "$app"
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
  dir="$(xcrun simctl get_app_container "$udid" love.graceconnect data)/Documents"
  for scene in studio reading;do
    if [[ "$scene" == reading ]]; then xcrun simctl ui "$udid" appearance dark;fi
    out="$temp/${device%% *}-$scene"
    SIMCTL_CHILD_GC_SCENE="$scene" xcrun simctl launch --terminate-running-process --stdout="$out.out" --stderr="$out.err" "$udid" love.graceconnect --enable-checked-mode --verify-entry-points -GraceReviewScene "$scene"
    for _ in {1..75}; do
      if [[ "$(cat "$dir/grace-review-ready" 2>/dev/null || true)" == "$scene" ]] ||
         grep -qs "GraceScene ready $scene" "$out.out" "$out.err"; then break;fi
      sleep 1
    done
    sleep 10
    for state in native started ready error; do
      if [[ "$(cat "$dir/grace-review-$state" 2>/dev/null || true)" == "$scene" ]]; then echo "GraceScene $state $scene"; fi
    done
    xcrun simctl io "$udid" screenshot "$temp/screens/${device%% *}-$scene.png"
    if [[ -s "$dir/grace-review-error" ]] ||
       { [[ "$(cat "$dir/grace-review-ready" 2>/dev/null || true)" != "$scene" ]] &&
         ! grep -qs "GraceScene ready $scene" "$out.out" "$out.err"; };then
      echo "Check rendering of $scene"
      grep -Eih 'GraceScene|FlutterError|overflowed by|exception caught|fatal error|StateError|Error:|exception|terminating|failed to|signal' "$out.out" "$out.err" |cut -c1-175|tail -14 || true
      xcrun simctl spawn "$udid" log show --style compact --last 4m --predicate 'process == "Runner"' |grep -Ei 'GraceScene|flutter|unhandled|crash|error:|exception|dart' |sed -E 's@https?://[^ ]+@[url]@g'|tail -16 |cut -c1-165 || true
      result=1
    fi
  done
  xcrun simctl terminate "$udid" love.graceconnect || true
  if [[ "$device" == iPad* ]]; then
    xcodebuild "${opts[@]}" -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO test-without-building >"$temp/tests.log" 2>&1 || {
      grep -Ei 'StoreKit|error:|failed|FAILED|Test Case' "$temp/tests.log" |cut -c1-245|tail -17
      exit 1
    }
    grep -E 'Test Case|Executed .* tests|TEST SUCCEEDED' "$temp/tests.log" |tail -10
  fi
  xcrun simctl shutdown "$udid"
done
exit "$result"
