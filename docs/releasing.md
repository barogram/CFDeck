# Apple release

1. Set MARKETING_VERSION and CURRENT_PROJECT_VERSION in `Apple/CFDeck.xcconfig`. Keep the User-Agent, website metadata and fallback links in sync. Add a heading such as `## v0.0.1` to CHANGELOG.md.
2. Run affected tests, check the staged tree and confirm that private documentation and build products are ignored. Tag the reviewed commit with the matching v-prefixed version. Do not replace published tags.
3. The release workflow runs the core tests on macOS and calls `scripts/package-apple.sh`. The script checks the version, iPhoneOS platform, arm64 architecture and absence of signing material, then builds the ZIP and SHA256SUMS under `dist-release/`.
4. GitHub Actions publishes the IPA and checksums and downloads them again for verification. Pages checks the release asset before updating the website. Confirm the public download and SHA256SUMS together.

Local and runner builds may have different checksums. Use the checksum file from the same build. No signing secrets are required.
