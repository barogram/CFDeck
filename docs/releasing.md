# Apple release

1. Set MARKETING_VERSION and CURRENT_PROJECT_VERSION in `Apple/CFDeck.xcconfig`. Keep the User-Agent, website metadata and fallback links in sync. Add a heading such as `## v0.0.1` to CHANGELOG.md.
2. Run affected tests, check the staged tree and confirm that private documentation and build products are ignored. Tag the reviewed commit with the matching v-prefixed version. Do not replace published tags.
3. The release workflow builds iOS and macOS independently. The iOS job runs the core tests and calls `scripts/package-apple.sh` to check the iPhoneOS target, arm64 architecture, version and absence of signing material. It writes an unsigned IPA and `SHA256SUMS` to `dist-release/`.
4. The Mac job calls `scripts/package-mac.sh` for an arm64 Mac Catalyst Release build. It checks the platform, architecture and ad hoc signature, then creates and verifies a DMG and a separate `.dmg.sha256` file in the same directory. No Developer ID or notarization secrets are used.
5. GitHub Actions waits for both jobs, verifies the checksums, publishes all four files and downloads them again for verification. Pages checks that both downloads and both checksum files are available before updating the website.

Local and runner builds may have different checksums. Use the checksum file from the same build. No signing secrets are required.

## Mac update signature

Starting with v0.0.7, after downloading the verified public DMG to `dist-release/v<version>/`, run `scripts/sign-mac-update.sh` on the tagged commit from the maintainer’s Mac with OpenSSL 3 or later. The script compares the release asset digest, size, tag and local public key before signing. It uploads only the 64-byte `.dmg.sig`. Keep a separate secure backup of the Ed25519 private key. Never add it to Git, build artifacts or Actions. Without this step the new release is still available for manual installation. The automatic installer refuses an unsigned update.

Verify the public signature and downloaded disk with the app's embedded verification key. The signed UTF-8 line contains `CFDeck-macOS-arm64 <version> <size> <lowercase-sha256>` and one trailing LF. This signature is independent of Apple's code signing and notarization.
