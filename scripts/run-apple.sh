#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device="${1:-$(xcrun simctl list devices available -j | python3 -c 'import sys,json
devices = json.load(sys.stdin)["devices"]
phones = [d for os,items in sorted(devices.items(),reverse=True) if ".iOS-" in os and int(os.split(".iOS-")[-1].split("-")[0]) >= 26 for d in items if d["name"].startswith("iPhone")]
print(next((d["udid"] for d in sorted(phones,key=lambda d:d["state"]!="Booted")), ""))')}"
[[ -n "$device" ]] || { echo 'Install an iOS 26+ simulator in Xcode.' >&2; exit 1; }
xcrun simctl bootstatus "$device" -b
xcodebuild -project CFDeck.xcodeproj -scheme CFDeck -configuration Debug -derivedDataPath "$PWD/.build-apple" -destination "platform=iOS Simulator,id=$device" build
xcrun simctl install "$device" .build-apple/Build/Products/Debug-iphonesimulator/CFDeck.app
# 只把显式允许的环境变量传入模拟器，不把值放进命令参数、工程或构建日志。
export SIMCTL_CHILD_CF_ACCOUNT_ID="${CF_ACCOUNT_ID:-}"
export SIMCTL_CHILD_CF_API_TOKEN="${CF_API_TOKEN:-}"
export SIMCTL_CHILD_CF_ACCOUNT_NAME="${CF_ACCOUNT_NAME:-}"
export SIMCTL_CHILD_CF_ALLOW_WRITES="${CF_ALLOW_WRITES:-0}"
open -a Simulator
xcrun simctl launch --terminate-running-process "$device" io.github.barogram.cfdeck.apple
