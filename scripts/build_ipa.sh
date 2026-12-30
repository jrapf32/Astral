#!/bin/bash
set -euo pipefail

rm -rf build/
mkdir -p build

echo "Build Started!"
echo

set +e
xcodebuild \
  -project astral.xcodeproj \
  -scheme astral \
  -configuration Debug \
  -sdk iphoneos \
  -arch arm64e \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS="Config/astral.entitlements" \
  archive \
  -archivePath "$PWD/build/astral.xcarchive" 2>&1 | tee "$PWD/build/xcodebuild.log" | xcpretty
BUILD_STATUS=${PIPESTATUS[0]}
if [ "$BUILD_STATUS" -ne 0 ]; then
  echo "xcodebuild failed with status $BUILD_STATUS"
  echo "----- raw errors from build/xcodebuild.log -----"
  grep -n -E "error:|fatal error:|BUILD FAILED|The following build commands failed" "$PWD/build/xcodebuild.log" | head -100
  exit "$BUILD_STATUS"
fi
set -e

APP_PATH="$PWD/build/astral.xcarchive/Products/Applications/astral.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Missing app at $APP_PATH"
  exit 1
fi
rm -rf "$PWD/build/Payload"
mkdir -p "$PWD/build/Payload"
cp -R "$APP_PATH" "$PWD/build/Payload/"

plutil -replace UIFileSharingEnabled -bool YES "$PWD/build/Payload/astral.app/Info.plist"

if ! command -v ldid >/dev/null 2>&1; then
  echo "ERROR: ldid not installed. Install with: brew install ldid" >&2
  exit 1
fi
if [ -f "$PWD/astral/phase0/LaraProbeDylib.c" ]; then
  PHASE0_SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
  PHASE0_APP="$PWD/build/Payload/astral.app"
  xcrun --sdk iphoneos clang -target arm64e-apple-ios16.0 \
    -isysroot "$PHASE0_SDK" -dynamiclib -O2 \
    -install_name @rpath/LaraProbe.dylib \
    "$PWD/astral/phase0/LaraProbeDylib.c" \
    -o "$PHASE0_APP/LaraProbe.dylib"
  cp "$PHASE0_APP/LaraProbe.dylib" "$PHASE0_APP/LaraProbePlain.dylib"
  ldid -SConfig/astral.entitlements "$PHASE0_APP/LaraProbe.dylib"
  ldid -S "$PHASE0_APP/LaraProbePlain.dylib"
fi
ldid -SConfig/astral.entitlements "$PWD/build/Payload/astral.app/astral"
(cd "$PWD/build" && /usr/bin/zip -qry astral.ipa Payload)

echo
echo "build successful!"
echo "ipa at: build/astral.ipa"
exit 0
