<p align="center"><img src="site/icon.png" alt="CFDeck" width="92"></p>

# CFDeck

[简体中文](README.zh-CN.md) · [Website](https://cfdeck.bevelic.dev/) · [Try online](https://cfdeck.bevelic.dev/#try) · [Download](https://github.com/barogram/CFDeck/releases/latest) · [Permissions](docs/token-permissions.md)

**SwiftUI** · iOS 26+ · iPadOS 26+ · macOS 26+ (Apple silicon) · [MIT](LICENSE)

CFDeck brings everyday Cloudflare operations to iPhone, iPad and Mac Catalyst. Find a DNS record across sites, check why a tunnel is offline, share a file from R2 or roll back a deployment from the same account.

## Get started

1. Open [Releases](https://github.com/barogram/CFDeck/releases/latest). On Apple silicon with macOS 26 or later, open the DMG and drag CFDeck into Applications. The Mac app is ad hoc signed and has not been notarized. For iPhone or iPad, download and sign the IPA before installing.
2. Enter a Cloudflare account ID and API token, or [import a local configuration](docs/getting-started.md). The default language is Simplified Chinese. Select English from the globe menu.
3. Local access starts read-only. Select **+** or **Read-only on this device** to review the credential and its services, then turn on **Allow resource changes** if needed. Cloudflare still enforces token permissions.

| Area | Actions |
| --- | --- |
| Overview | Chart traffic by domain, check renewals, tunnel health, Worker errors and failing Pages deployments |
| Sites | Manage zones, filter DNS records across domains by proxy status, check public DNS answers, edit records, import/export BIND files, request Origin CA certificates from a CSR, manage renewals and redirects |
| Network | Manage tunnels, hostnames, private routes, virtual networks, self-hosted Access applications and policies |
| Storage | Manage R2 buckets, custom domains, lifecycle and CORS rules. Transfer files with separate S3 credentials |
| Mail | Manage forwarding rules, catch-all, destinations and mail DNS. Connect Resend separately |
| API tokens | Enable **Show API token management** in Settings. Scope policies by zone, account or user. Review validity and IP filters, disable, rotate or delete cloud tokens |
| Workers | Manage routes, secrets, domains, Cron triggers, logging and tags. Inspect bindings and shift production traffic between versions |
| Pages | Manage projects, domains, production and preview variables, secrets and build settings. Deploy a Git branch, read logs, retry or roll back |
| AI | Review gateway logs and usage, edit routes and aliases, run embeddings and speech recognition |
| Integrations | Connect Tailscale, Headscale and Pangolin with their own credentials |

## Local data

**No app telemetry, ads, crash uploads or background polling.** CFDeck talks to the configured APIs directly. It reads process environment variables and local JSON, then keeps an encrypted workspace on the device. Startup needs no app password or Keychain prompt. The local encryption key and ciphertext share a private directory. Anyone who can read both can recover its contents. See [Security](SECURITY.md).

Open Settings → Software Update to check GitHub Releases. Automatic checks are off by default. When enabled, Mac downloads verified updates and keeps a backup when installing at next launch. On iPhone and iPad, download the IPA and sign it before installing.

[Manual sync](docs/getting-started.md#配置同步) is off by default. Use an iCloud Drive folder or HTTPS WebDAV to compare and merge encrypted accounts. Keep the sync key separate. Imported credentials start read-only. HTTP and SOCKS5 proxies can be set for the app or per account.

The Apple edition starts at **v0.0.1**. Previous cross-platform releases remain available under their original tags. Credentials from earlier editions are not migrated automatically.

[Installation](docs/getting-started.md) · [Development](docs/development.md) · [Validation](docs/acceptance.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)

If CFDeck fits your workflow, a GitHub star helps other developers find it. Please [report issues](https://github.com/barogram/CFDeck/issues) with sensitive details removed.
