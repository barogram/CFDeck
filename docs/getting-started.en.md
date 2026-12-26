# Getting started with CFDeck

[简体中文](getting-started.md) · [Interactive preview](https://cfdeck.bevelic.dev/?lang=en#try) · [Release downloads](https://github.com/barogram/CFDeck/releases/latest)

## Install

- **Mac** requires Apple silicon and macOS 26 or later. Download the DMG and the matching `.dmg.sha256` file. From a directory containing just that release, run `shasum -a 256 -c CFDeck-*-macOS-arm64.dmg.sha256`. Open the disk image and drag CFDeck into Applications. The app is ad hoc signed and has not been notarized.
- **iPhone and iPad** require iOS or iPadOS 26 or later. Download the unsigned IPA and `SHA256SUMS` to the same directory. Run `shasum -a 256 -c SHA256SUMS`. You must sign the IPA before installing it on a device.
- **Xcode** can run the source directly. Open `CFDeck.xcodeproj`, choose the CFDeck scheme and a simulator, then press ⌘R. For a device, select your development team and an available bundle ID under Signing & Capabilities. Follow [Apple's device instructions](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device).

## First connection

Use the globe button on the connection screen to select English. You can also change the language in Settings.

1. Copy the Account ID from your [Cloudflare dashboard](https://dash.cloudflare.com/).
2. [Create a token](https://dash.cloudflare.com/profile/api-tokens) with the [permissions](token-permissions.md) for the products you use. For a first DNS lookup, grant Zone Read and DNS Read for just the domains you need.
3. Enter both values and select **Connect**. Select the account name in Overview to switch accounts.
4. To make changes, select **+** or **Read-only on this device**. Check which services use that credential. Turn on **Allow resource changes** and save. To turn it off, open the account and credential in Settings.

A dedicated service token takes priority over the account default. A 403 response usually means the token is missing a permission or the resource falls outside its scope. Changing the local switch cannot grant Cloudflare permissions. Removing a local credential does not revoke the token at Cloudflare.

## Common tasks

- **Domains & sites** combines Cloudflare zones and registrations in the current account. Select **Registered here** for auto-renewal. Missing DNS counts, registrars or expiration dates can reflect [token permissions](token-permissions.md) or incomplete registry data.
- **Find a domain** suggests names from a keyword. Select **Check now** to verify availability and prices, or choose **Exact domain**. Reserved names and unsupported extensions can also be unavailable. Complete purchases on Cloudflare.
- **Email Routing** lists ordinary rules and enabled counts separately from catch-all. If routing is on but misconfigured, open the domain and check **Mail delivery & MX / SPF**.
- On wide screens, use the row buttons to jump to versions, deployments, files or logs. On iPhone, swipe right or long-press the row. Counts marked “Loaded” or “On page” cover only those resources.
- **DNS search** starts with All domains. Enter `blo` and press Return to find a record such as `blog.example.org`. Filter by type or proxy status. Select the record to edit it. When adding a record, choose a domain, then enter `@` for the root or `blog` for a subdomain. Use the full name for nested hosts. Import and export are available from a single domain.
- **Workers** lets you rename a Worker with Edit → Worker name → Save. Review the new name and confirm. Check any deployment tools and URLs that refer to the old name. Under Versions & variables, uploading a single JavaScript ES module or editing a text variable creates an undeployed version. Deploy it explicitly from Versions or split traffic between two versions.
- **Pages** keeps production and preview settings separate. Select a project → Resource bindings, choose the environment and add a binding to an existing resource. Deploy the project for the new binding to take effect. Removing the binding leaves the underlying resource intact.
- **R2** uses a Cloudflare API token for buckets and policies, and separate S3 credentials for objects. Set a public base URL before copying public links. Check the prefix before saving a lifecycle rule. An empty prefix can match every object in a bucket.
- **Access** service tokens authenticate clients to protected apps. Save the secret at creation or rotation. To manage Cloudflare API tokens instead, turn on **Show API token management** in Settings and use a [dedicated credential](token-permissions.md#cloudflare-token-management).

## Local configuration

At launch, the app checks `CF_ACCOUNT_ID` and `CF_API_TOKEN` in its process environment. Both must be present. Optional variables are `CF_ACCOUNT_NAME` and `CF_ALLOW_WRITES=1`. Apps launched from Finder may not inherit your shell environment. CFDeck does not execute shell startup files.

On Mac, CFDeck also looks for `~/.config/cfdeck/config.json` and then `CFDeck/config.json` under Application Support. On iOS, the app reads only its own container. You can import a file from the connection screen or Settings.

```json
{
  "name": "Cloudflare",
  "accountID": "<32-character-account-id>",
  "token": "<API-token>",
  "allowWrites": false
}
```

The source file is plain text. Keep it private. On Mac, use mode 700 for the directory and 600 for the file. With no external configuration, the app restores the encrypted workspace. A changed external configuration updates the default credential for that account ID. Dedicated tokens and integrations remain separate. See [Security](../SECURITY.md).

## Sync

Sync is manual and off by default. In Settings, choose a dedicated iCloud Drive folder or an HTTPS WebDAV directory. Save the sync key separately. Use the same key on each device. Compare both copies, choose which account settings to keep and confirm the merge. Saving the settings alone does not upload accounts.

The encrypted sync file contains account credentials. Removing a local account does not delete the remote copy. Imported accounts start read-only. Proxy settings, local write permissions, device and sync keys, and WebDAV credentials stay on the device. WebDAV updates require a strong ETag.

## Network and updates

An app-wide HTTP CONNECT or SOCKS5 proxy takes priority over account settings. Proxy authentication is not supported. Public DNS checks send the selected hostname and type to Cloudflare's resolver. A DNS answer alone does not establish that the web server is reachable.

Open Settings → Software Update to check GitHub Releases. Automatic checks are optional and run at most once per day when the app opens or returns to the foreground. On Mac, install CFDeck in a writable Applications folder. The updater verifies each download and keeps a backup before replacing the app. On iPhone and iPad, sign the downloaded IPA before installing it.
