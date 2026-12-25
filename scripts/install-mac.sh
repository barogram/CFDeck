#!/bin/bash
# 用同一卷上的已验证副本交换应用，避免中途失败留下不完整的安装。
set -euo pipefail
cd "$(dirname "$0")/.."
source_app=${1:-"$PWD/.build-apple/Build/Products/Debug-maccatalyst/CFDeck.app"}
target=/Applications/CFDeck.app
bundle=io.github.barogram.cfdeck.apple
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Apple/CFDeck.xcconfig)
check_bundle() {
  [[ ! -L "$1" && "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist")" == "$bundle" ]]
}
check_bundle "$source_app"
[[ "$(plutil -extract CFBundleShortVersionString raw "$source_app/Contents/Info.plist")" == "$version" ]]
codesign --verify --strict --deep "$source_app"
if [[ -e "$target" ]]; then
  check_bundle "$target"
fi
backup="$HOME/Library/Application Support/CFDeck Backups"
mkdir -p "$backup"
stage=$(mktemp -d /Applications/.cfdeck-install.XXXXXXXX)
ditto "$source_app" "$stage/CFDeck.app"
codesign --verify --strict --deep "$stage/CFDeck.app"
if [[ -d "$target" ]]; then
  swift -e '
import AppKit
let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == "/Applications/CFDeck.app" }
for app in apps {
  guard app.terminate() else { exit(1) }
  let deadline = Date().addingTimeInterval(12)
  while !app.isTerminated && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
  guard app.isTerminated else { exit(1) }
}'
  previous=$(plutil -extract CFBundleShortVersionString raw "$target/Contents/Info.plist")
  saved=$(mktemp -d "$backup/$(date +%Y%m%d-%H%M%S)-$previous.XXXXXXXX")
  swift -e 'import Darwin
if renamex_np(CommandLine.arguments[1], CommandLine.arguments[2], UInt32(RENAME_SWAP)) != 0 {
  perror("renamex_np")
  exit(1)
}' "$stage/CFDeck.app" "$target"
  mv "$stage/CFDeck.app" "$saved/CFDeck.app"
  echo "Backup $saved/CFDeck.app"
else
  mv "$stage/CFDeck.app" "$target"
fi
rmdir "$stage"
codesign --verify --strict --deep "$target"
echo "Installed CFDeck $version at $target"
if [[ ${2:-} != --no-launch ]]; then
  open "$target"
fi
