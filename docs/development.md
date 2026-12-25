# Native development

Open `CFDeck.xcodeproj` in Xcode with the iOS 26 SDK or newer. Choose CFDeck, select a simulator or My Mac (Mac Catalyst), then Run. No JavaScript runtime, package registry or Rust toolchain is required.

- `Apple/CFDeck/Core` contains REST requests, credential selection, local persistence, DNS rules, editing contracts and S3 transfers.
- `Apple/CFDeck/Views` holds feature-specific screens. Navigation is in `CFDeckApp.swift`. The same SwiftUI targets serve iPhone, iPad and Mac Catalyst.
- `Apple/Tests` exercises the core as a Swift package. `Apple/UITests` launches a separate workspace with an in-memory API in Debug. Release excludes the test transport.
- `site` is a static bilingual site. Version and repository settings live in `site/site.js`. Update the fallback anchors and labels in `site/index.html` at the same time.

```sh
swift test -Xswiftc -warnings-as-errors
xcodebuild -project CFDeck.xcodeproj -scheme CFDeck -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO test
scripts/package-apple.sh
scripts/package-mac.sh
```

Adjust the simulator name to one installed locally. For a scoped edit use the matching test filter. Never commit account settings, exported zone files, simulator data or diagnostic archives. See [release steps](releasing.md) and [security](../SECURITY.md).
