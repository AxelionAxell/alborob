#!/usr/bin/env bash
#
# make-ipa.sh - build alborob.ipa on a Mac.
#
#   Signed:    TEAM_ID=ABCDE12345 ./scripts/make-ipa.sh
#   Unsigned:  UNSIGNED=1 ./scripts/make-ipa.sh
#
# Signed output is installable through Xcode > Window > Devices, Apple
# Configurator, or Sideloadly. Unsigned output needs to be signed afterwards
# (ldid -S, Sideloadly, AltStore, ...).
#
set -euo pipefail

cd "$(dirname "$0")/.."

MODE="signed"
if [[ "${UNSIGNED:-0}" == "1" ]]; then
  MODE="unsigned"
elif [[ -z "${TEAM_ID:-}" ]]; then
  echo "TEAM_ID is unset. Run with TEAM_ID=XXXXXXXXXX, or UNSIGNED=1 for an unsigned build." >&2
  exit 2
fi

echo "==> mode: $MODE"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version

rm -rf build
mkdir -p build

if [[ "$MODE" == "signed" ]]; then
  xcodebuild \
    -project alborob.xcodeproj \
    -scheme alborob \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_STYLE=Automatic \
    build
else
  xcodebuild \
    -project alborob.xcodeproj \
    -scheme alborob \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGN_ENTITLEMENTS="" \
    build
fi

APP="$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name '*.app' -print -quit)"
[[ -n "$APP" ]] || { echo "build produced no .app" >&2; exit 1; }

echo "==> app: $APP"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP/Info.plist" || true
file "$APP/alborob" || true

rm -rf build/ipa
mkdir -p build/ipa/Payload
cp -R "$APP" build/ipa/Payload/
( cd build/ipa && zip -qry ../alborob.ipa Payload )

echo "==> build/alborob.ipa"
ls -lh build/alborob.ipa
