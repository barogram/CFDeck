<p align="center">
  <img src="site/icon.png" alt="" width="88">
</p>
<h1 align="center">CFDeck</h1>
<p align="center">Manage Cloudflare from your Mac, iPhone or iPad</p>
<p align="center">
  <a href="https://cfdeck.bevelic.dev/?lang=en">Website</a> ·
  <a href="https://cfdeck.bevelic.dev/?lang=en#try">Interactive preview</a> ·
  <a href="https://github.com/barogram/CFDeck/releases/latest">Download</a> ·
  <a href="docs/getting-started.en.md">Getting started</a> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

CFDeck is an open-source Cloudflare client built with SwiftUI. The overview shows 24 hours of traffic across your domains, upcoming renewals, unhealthy tunnels and failed deployments. Open a service to change a DNS record, move traffic between Worker versions or find the step that failed in a Pages build.

<p align="center">
  <a href="site/mac.webp"><img src="site/mac.webp" alt="Mac sidebar and overview with traffic, tunnels and domain renewals" width="71%"></a>
  <a href="site/phone.webp"><img src="site/phone.webp" alt="Overview and navigation on iPhone" width="24.5%"></a>
</p>

## Try it in your browser

Open the [interactive preview](https://cfdeck.bevelic.dev/?lang=en#try). You don't need an account or a token.

- Switch domains in Overview and compare request counts and bandwidth.
- Search DNS for `blo`. Open `blog.example.org` and change the record or toggle the proxy.
- Open Workers, use the slider to send 5% of requests to the new version, then select **Apply split**.

Changes affect only the sample data on the page. Select **Reset** to start over. Install the app to connect your own account.

## Install

| Device | Package |
| --- | --- |
| Apple silicon Mac, macOS 26 or later | [Download the DMG](https://cfdeck.bevelic.dev/?lang=en#download). Open it and drag CFDeck into Applications. The app is ad hoc signed and has not been notarized by Apple. |
| iPhone or iPad, iOS or iPadOS 26 or later | [Download the unsigned IPA](https://cfdeck.bevelic.dev/?lang=en#download) and sign it before installing. You can also run the project from Xcode. |

[GitHub Releases](https://github.com/barogram/CFDeck/releases/latest) includes both packages, SHA-256 checksums and release notes. You can enable automatic checks in **Settings → Software Update**. On Mac, CFDeck verifies the download and backs up the old app before installing at the next launch. On iPhone and iPad, you must sign each update.

## Connect an account

1. Copy your account ID from the [Cloudflare dashboard](https://dash.cloudflare.com/). Follow the [permissions guide](docs/token-permissions.md) to [create a token](https://dash.cloudflare.com/profile/api-tokens) for the services and domains you use.
2. On the connection screen, use the globe menu to switch from Simplified Chinese to English. Enter the account ID and token, then select **Connect**. Access starts read-only. Select the account name in Overview to switch accounts.
3. To edit a resource, select **Read-only on this device** or **+**. Check which services share the credential, turn on **Allow resource changes** and save. If Cloudflare returns 403, check the token's permissions and resource scope.

A single token can serve several products. You can also keep the default token read-only and give Workers a dedicated deployment token. Dedicated tokens take priority. CFDeck never retries a denied write with a different token.

On Mac, press <kbd>⌘</kbd> <kbd>K</kbd> to search DNS across all domains or <kbd>⌘</kbd> <kbd>,</kbd> to open Settings.

## What you can manage

| Service | Actions |
| --- | --- |
| Domains & sites | Check site status, DNS count, registrar and expiration in one row. Add, pause or remove a site and manage auto-renewal for registrations in this account. Check availability and pricing before buying on Cloudflare. |
| DNS | Search across domains, filter by type or proxy status, edit 21 record types, toggle the proxy in bulk, import or export BIND files and check public DNS answers. |
| SSL and redirects | Change SSL/TLS settings, request an Origin CA certificate with a CSR, revoke a certificate and manage bulk redirects. |
| Workers | Create, rename or delete a Worker. Manage domains, routes, secrets, Cron triggers, logging and tags. Upload a single JavaScript module, edit text variables, review versions and split traffic. |
| Pages | Manage projects and domains. Configure variables, secrets and bindings for production and preview separately. Deploy a Git branch, read logs, retry a build or roll back. |
| Tunnel and Access | Manage tunnels, public hostnames, private networks, hostname routes and virtual networks. Configure self-hosted apps, policies and service tokens. |
| R2 | Manage buckets, custom domains, public access, CORS and lifecycle rules. With S3 credentials, upload, download, copy or delete objects and copy URLs or Markdown links. |
| Email Routing | Compare routing status, enabled rules and catch-all settings by domain. Generate aliases, edit rules and catch-all behavior, manage destinations and configure mail DNS. |
| AI Gateway and Workers AI | Manage gateways, domains, routes and model aliases. Inspect logs, submit ratings, check usage, generate embeddings and transcribe audio. |
| API tokens | Enable **Show API token management** in Settings. Scope policies by zone, account or user. Set validity and IP restrictions, disable, roll or revoke tokens. |

[Supported actions and limits](docs/capabilities.md#english) · [Permissions and optional connections](docs/token-permissions.md)

Tailscale, Headscale, Pangolin and Resend use their own credentials. Your VPN client still handles the network connection.

## Data and privacy

CFDeck connects directly to the services you configure. It includes no telemetry, ads, crash uploads or background polling. Once connected, you can reopen your workspace without entering a password.

- The app checks environment variables and [local configuration files](docs/getting-started.en.md#local-configuration) first. It doesn't use Keychain. The encrypted workspace and its key share a private directory. Anyone who can read both files can recover the credentials. Imported JSON files remain in plain text.
- [Manual sync](docs/getting-started.en.md#sync) is off by default. Compare and merge encrypted accounts through iCloud Drive or HTTPS WebDAV. Keep the sync key separate.
- You can set an HTTP CONNECT or SOCKS5 proxy for one account or the entire app. The app proxy takes priority. See [Security](SECURITY.md) for network destinations and storage details.

## Run from source

Open `CFDeck.xcodeproj` in Xcode 26 or later. Choose the `CFDeck` scheme and an iPhone simulator, iPad simulator or My Mac (Mac Catalyst). Press <kbd>⌘</kbd> <kbd>R</kbd>. See [Development](docs/development.md) for build and test commands.

Still opening the Cloudflare dashboard for a task you do often? [Open an issue](https://github.com/barogram/CFDeck/issues/new/choose) with the screen you started on and the action you needed. Remove tokens, account IDs, domains and request bodies first. Report security issues [privately](SECURITY.md).

[Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)

CFDeck is an independent project with no affiliation to Cloudflare.
