#!/bin/bash
# 只发布更新清单的公开签名。签名私钥始终留在维护者的设备上。
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
repo=barogram/CFDeck
version=$(awk '$1 == "MARKETING_VERSION" {print $3}' Apple/CFDeck.xcconfig)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
tag="v$version"
[[ "$(git rev-parse "$tag^{commit}")" = "$(git rev-parse HEAD)" ]]
[[ "$(gh api "repos/$repo/commits/$tag" --jq .sha)" = "$(git rev-parse HEAD)" ]]
asset="CFDeck-$version-macOS-arm64.dmg"
file="dist-release/$tag/$asset"
[[ -f "$file" && ! -L "$file" ]]
size=$(stat -f %z "$file")
digest=$(shasum -a 256 "$file" | awk '{print $1}')
[[ "$digest" =~ ^[0-9a-f]{64}$ ]]
remote=$(gh api "repos/$repo/releases/tags/$tag" --jq \
  "select(.draft == false and .prerelease == false) | .assets[] | select(.name == \"$asset\") | [.size, .digest] | @tsv")
[[ "$remote" = "$size"$'\t'"sha256:$digest" ]]
key="$HOME/.config/cfdeck/release-keys/update-ed25519.pem"
[[ -f "$key" && ! -L "$key" && "$(stat -f %Lp "$key")" = 600 ]]
public=$(openssl pkey -in "$key" -pubout -outform DER | tail -c 32 | openssl base64 -A)
grep -Fq "static let publicKey = \"$public\"" Apple/CFDeck/Core/SoftwareUpdate.swift
tmp=$(mktemp -d)
trap 'rm -f "$tmp/manifest" "$tmp/public.pem" "$tmp/$asset.sig"; rmdir "$tmp"' EXIT
printf 'CFDeck-macOS-arm64 %s %s %s\n' "$version" "$size" "$digest" >"$tmp/manifest"
openssl pkeyutl -sign -inkey "$key" -rawin -in "$tmp/manifest" -out "$tmp/$asset.sig"
openssl pkey -in "$key" -pubout -out "$tmp/public.pem"
openssl pkeyutl -verify -rawin -pubin -inkey "$tmp/public.pem" -in "$tmp/manifest" -sigfile "$tmp/$asset.sig"
[[ "$(stat -f %z "$tmp/$asset.sig")" = 64 ]]
gh release upload "$tag" "$tmp/$asset.sig" --repo "$repo"
