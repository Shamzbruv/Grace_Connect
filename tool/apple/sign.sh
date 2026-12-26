#!/bin/bash
# No release, review or tester-group operation. Run only on a disposable hosted Mac.
set -euo pipefail
umask 077
[[ "${GITHUB_ACTIONS:-}" == true && "$GITHUB_EVENT_NAME" == workflow_dispatch &&
   "$GITHUB_REF" == refs/heads/prep/apple-2.0.4-46 && "$RUNNER_ENVIRONMENT" == github-hosted ]]
: "${RUNNER_TEMP:?}" "${P12_PASSWORD:?}" "${MAPS_IOS_KEY:?}" "${RECIPIENT_CERT_B64:?}"
keychain="$RUNNER_TEMP/signing.keychain-db"
password=$(openssl rand -hex 32)
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -f "$RUNNER_TEMP/distribution.p12" ios/Runner/GoogleService-Info.plist ios/Flutter/MapsKeys.xcconfig
}
trap cleanup EXIT
printf '%s' "$DISTRIBUTION_P12_B64" | base64 -D >"$RUNNER_TEMP/distribution.p12"
printf '%s' "$RECIPIENT_CERT_B64" | base64 -D >"$RUNNER_TEMP/recipient.pem"
printf '%s' "$FIREBASE_PLIST_B64" | base64 -D >ios/Runner/GoogleService-Info.plist
[[ "$MAPS_IOS_KEY" =~ ^[A-Za-z0-9_-]+$ ]]
printf 'GOOGLE_MAPS_API_KEY_IOS=%s\n' "$MAPS_IOS_KEY" >ios/Flutter/MapsKeys.xcconfig
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 5400 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$RUNNER_TEMP/distribution.p12" -k "$keychain" -P "$P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain"
security list-keychains -d user -s "$keychain"
unset P12_PASSWORD DISTRIBUTION_P12_B64 FIREBASE_PLIST_B64 MAPS_IOS_KEY
bash tool/apple/archive.sh signing
xcodebuild -exportArchive -archivePath "$RUNNER_TEMP/Grace.xcarchive" -exportPath "$RUNNER_TEMP/export" \
  -exportOptionsPlist "$RUNNER_TEMP/ExportOptions.plist"
ipa=("$RUNNER_TEMP"/export/*.ipa)
[[ ${#ipa[@]} == 1 && -s "${ipa[0]}" ]]
unzip -q "${ipa[0]}" -d "$RUNNER_TEMP/check"
python3 tool/apple/verify.py --distribution --app "$RUNNER_TEMP/check/Payload/Runner.app" --number "$BUILD_NUMBER"
ditto -c -k "$RUNNER_TEMP/Grace.xcarchive/dSYMs" "$RUNNER_TEMP/export/Symbols.zip"
mkdir "$RUNNER_TEMP/sealed"
for path in "${ipa[0]}" "$RUNNER_TEMP/export/Symbols.zip"; do
  "$(brew --prefix openssl@3)/bin/openssl" cms -encrypt -binary -aes-256-gcm -outform DER \
    -in "$path" -out "$RUNNER_TEMP/sealed/$(basename "$path").cms" "$RUNNER_TEMP/recipient.pem"
done
