#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Apple/CFDeck.xcconfig)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
if [[ "${GITHUB_REF_TYPE:-}" == tag && "${GITHUB_REF_NAME:-}" != "v$version" ]]; then
  echo "Tag does not match CFDeck.xcconfig" >&2
  exit 1
fi

# 在 Intel Runner 上同样只构建 Apple Silicon，避免跟随构建机选择架构。
xcodebuild -project CFDeck.xcodeproj -scheme CFDeck -configuration Release \
  -destination 'generic/platform=macOS,variant=Mac Catalyst' -derivedDataPath "$PWD/.build-apple" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY=- \
  INFOPLIST_KEY_LSApplicationCategoryType=public.app-category.developer-tools build

output="$PWD/dist-release"
mkdir -p "$output"
stage=$(mktemp -d "$output/.mac.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/image/CFDeck.app"
mkdir -p "$stage/image"
ditto --norsrc --noextattr --noacl .build-apple/Build/Products/Release-maccatalyst/CFDeck.app "$app"
plist="$app/Contents/Info.plist"
binary="$app/Contents/MacOS/CFDeck"
[[ "$(plutil -extract CFBundleShortVersionString raw "$plist")" == "$version" ]]
[[ "$(plutil -extract CFBundleSupportedPlatforms.0 raw "$plist")" == MacOSX ]]
[[ "$(plutil -extract LSMinimumSystemVersion raw "$plist")" == 26.0 ]]
[[ "$(xcrun lipo -archs "$binary")" == arm64 ]]
xcrun vtool -show-build "$binary" | grep -E 'platform +MACCATALYST$' >/dev/null
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv "$app" 2>&1 | grep '^Signature=adhoc$' >/dev/null
[[ ! -e "$app/Contents/embedded.provisionprofile" ]]
ln -s /Applications "$stage/image/Applications"
asset="CFDeck-$version-macOS-arm64.dmg"
hdiutil create -fs HFS+ -volname "CFDeck $version" -srcfolder "$stage/image" -format UDZO "$stage/$asset"
hdiutil verify "$stage/$asset"
(
  cd "$stage"
  shasum -a 256 "$asset" > "$asset.sha256"
  mv "$asset" "$asset.sha256" "$output/"
)
cd "$output"
shasum -a 256 -c "$asset.sha256"
echo "$output/$asset"
