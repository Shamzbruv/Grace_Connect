#!/bin/bash
# Hosted macOS runner only. Always archive from the workspace with its extension.
set -euo pipefail
: "${RUNNER_TEMP:?}" "${BUILD_NUMBER:?}"
[[ "$BUILD_NUMBER" =~ ^[1-9][0-9]{0,8}$ ]] && (( BUILD_NUMBER >= 46 )) || exit 2
case "$1" in
  unsigned) flags=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO GC_COMPILE_ONLY=YES); mode=(--compile-only);;
  signing) flags=(CODE_SIGNING_ALLOWED=YES); mode=(--distribution);;
  *) exit 2;;
esac
archive="$RUNNER_TEMP/Grace.xcarchive"
xcodebuild -version
sdk=$(xcrun --sdk iphoneos --show-sdk-version)
(( ${sdk%%.*} >= 26 )) || exit 3
python3 tool/apple/catalog.py --check
python3 tool/apple/verify.py "${mode[@]}"
flutter build ios --release --config-only --no-codesign --no-pub \
  --build-name=2.0.4 --build-number="$BUILD_NUMBER" >"$RUNNER_TEMP/config.log" 2>&1 || {
  if [[ "$1" == unsigned ]]; then tail -30 "$RUNNER_TEMP/config.log"; fi
  exit 4
}
(cd ios && pod install --deployment)
if [[ "$1" == signing ]]; then python3 tool/apple/profiles.py; fi
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -sdk iphoneos \
  -configuration Release -destination generic/platform=iOS -archivePath "$archive" \
  FLUTTER_BUILD_NUMBER="$BUILD_NUMBER" FLUTTER_BUILD_NAME=2.0.4 COMPILER_INDEX_STORE_ENABLE=NO \
  "${flags[@]}" archive >"$RUNNER_TEMP/build.log" 2>&1 || {
  if [[ "$1" == unsigned ]]; then
    grep -Ei 'error:|^Error|Exception:|FAILED|^Failed|not found|^The following build commands' "$RUNNER_TEMP/build.log" | cut -c1-320 | tail -35 || true
  fi
  exit 5
}
python3 tool/apple/verify.py "${mode[@]}" --app "$archive/Products/Applications/Runner.app" --number "$BUILD_NUMBER" | tee "$RUNNER_TEMP/verification.txt"
echo "Source $GITHUB_SHA • iOS SDK $sdk" >>"$RUNNER_TEMP/verification.txt"
