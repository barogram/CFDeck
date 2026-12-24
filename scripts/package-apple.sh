#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Apple/CFDeck.xcconfig)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
if [[ -n "${GITHUB_REF_NAME:-}" && "${GITHUB_REF_TYPE:-}" == tag ]]; then
  [[ "$GITHUB_REF_NAME" == "v$version" ]] || { echo "Tag does not match CFDeck.xcconfig" >&2; exit 1; }
fi
output="$PWD/dist-release"
mkdir -p "$output"
stage=$(mktemp -d "$output/.package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
# 直接编译设备目标，绝不将模拟器二进制装进 Payload。
xcodebuild -project CFDeck.xcodeproj -scheme CFDeck -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/.build-apple" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
  build
app="$stage/Payload/CFDeck.app"
mkdir -p "$stage/Payload"
ditto --norsrc --noextattr --noacl ".build-apple/Build/Products/Release-iphoneos/CFDeck.app" "$app"
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")" == "$version" ]]
[[ "$(plutil -extract CFBundleSupportedPlatforms.0 raw "$app/Info.plist")" == iPhoneOS ]]
[[ "$(xcrun lipo -archs "$app/CFDeck")" == arm64 ]]
xcrun vtool -show-build "$app/CFDeck" | grep -Eq 'platform +IOS$'
[[ ! -e "$app/embedded.mobileprovision" && ! -e "$app/_CodeSignature" ]]
if codesign -d "$app" >/dev/null 2>&1; then
  echo "Unexpected signature" >&2
  exit 1
fi
archive="CFDeck-$version-unsigned.ipa"
(
  cd "$stage"
  /usr/bin/zip -qry "$archive" Payload
  /usr/bin/unzip -tq "$archive"
  shasum -a 256 "$archive" > SHA256SUMS
  mv "$archive" SHA256SUMS "$output/"
)
cd "$output"
shasum -a 256 -c SHA256SUMS
echo "$output/$archive"
