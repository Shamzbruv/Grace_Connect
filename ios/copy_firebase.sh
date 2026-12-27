#!/bin/sh
set -eu
src="$SRCROOT/Runner/GoogleService-Info.plist"
dest="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/GoogleService-Info.plist"
if [ ! -s "$src" ]; then
  if [ "${GC_COMPILE_ONLY:-NO}" = YES ] && {
    [ "${CODE_SIGNING_ALLOWED:-YES}" = NO ] ||
    { [ "${PLATFORM_NAME:-}" = iphonesimulator ] && [ "${CONFIGURATION:-}" = Debug ] &&
      [ "${FLUTTER_TARGET:-}" = tool/apple/capture.dart ]; }
  }; then
    rm -f "$dest"
    echo 'Compile-only build without Firebase runtime configuration'
    exit 0
  fi
  echo 'error: Install the local Grace Connect Firebase iOS plist before signing or running.'
  exit 1
fi
read_field() { /usr/libexec/PlistBuddy -c "Print :$1" "$src"; }
if [ "$(read_field BUNDLE_ID)" != "$PRODUCT_BUNDLE_IDENTIFIER" ] ||
   [ "$(read_field PROJECT_ID)" != graceconnect-9a97c ] ||
   [ -z "$(read_field GOOGLE_APP_ID)" ] || [ -z "$(read_field API_KEY)" ]; then
  echo 'error: Wrong or incomplete Firebase iOS configuration'
  exit 1
fi
mkdir -p "$(dirname "$dest")"
install -m 644 "$src" "$dest"
