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

The app icon is an Icon Composer document at `Apple/CFDeck/AppIcon.icon`. Use its Default and Dark renditions for the website and the transparent foreground for the in-app mark. Keep the privacy manifest in sync with API use.

For a local Mac installation, run `scripts/install-mac.sh /path/to/CFDeck.app`. The script verifies the bundle ID, version and signature, closes the installed CFDeck, backs up its bundle under `~/Library/Application Support/CFDeck Backups` and replaces it in Applications. User data is stored separately.

## Website

Open `site/index.html` directly, or run `python3 -m http.server 8080 --bind 127.0.0.1 --directory site` and visit localhost. Chinese copy lives in the HTML. Match each `data-i18n` key to the English text in `site/site.js`. Use `?lang=en#try` or `?lang=zh-CN#try` to link directly to the preview. Explicit language links override the saved browser preference. Keep the default version, update notice and no-script download URLs in sync with the release.

The interactive preview is isolated in `site/playground.js` and `site/playground.css`. Use reserved example domains and documentation IP ranges only. No credentials or network requests belong in the preview. Use the isolated overview fixture for device screenshots. Check the language switch, the DNS search and the Worker slider at both phone and desktop widths. GitHub Pages publishes only the contents of `site/`.
