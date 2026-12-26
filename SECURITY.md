# Security

Use [private vulnerability reporting](https://github.com/barogram/CFDeck/security/advisories/new) if enabled. Otherwise contact a maintainer privately. Keep credentials, private hostnames, account data and request bodies out of issues.

The workspace is stored as AES-GCM ciphertext in Application Support/CFDeck/accounts.enc. Its random key lives in device.key. The directory uses mode 0700 and files use 0600. iOS file protection is applied to the stored files. The directory is excluded from backup. There is no Keychain request or app passphrase.

Anyone who can read both files can decrypt them. Protect your login session and device. Losing the key makes the workspace unreadable. Keep a secure way to reissue your tokens. Imported JSON and shell variables remain under your control and may be plaintext.

Cloudflare and integration credentials are selected separately. API clients reject redirects. Use only trusted HTTPS origins and proxies. If you suspect disclosure, revoke keys at each provider before removing the local credentials.

Updates use preflight reads where possible. A concurrent change between verification and server acceptance can still race. Refresh after a timeout before retrying a mutation.

## Network and privacy

CFDeck includes no telemetry, advertising SDK, device fingerprinting or crash reporter. There is no CFDeck relay, scheduled background refresh, menu bar helper or launch service. The app calls Cloudflare and the integrations you configure. Overview charts request your service metrics from Cloudflare. Domains & sites queries Cloudflare WHOIS for site names missing from your registration list when a Registrar token is configured. Domain search sends the text you submit to Cloudflare Registrar. Public DNS checks send the selected name and type to cloudflare-dns.com. A proxy check requests Cloudflare's public IP list without account credentials.

App-level HTTP CONNECT or SOCKS5 settings override per-account routes. A failed explicit proxy does not fall back to a direct request. Local network access may be requested for a proxy or private endpoint. File access uses system pickers and user-directed drops. Image paste requires an explicit action. Transcription uses a chosen WAV file and does not use the microphone.

This website uses local assets, stores a language preference in the browser and includes no analytics scripts. Hosting providers, the operating system and third-party services may have their own logging or diagnostics policies.

## Optional account sync

Sync is off by default. Comparing reads a file from a folder you select (including iCloud Drive) or an HTTPS WebDAV directory. The system manages iCloud Drive transfers. WebDAV uses a username and password over TLS. Use an app password and a dedicated directory. The service can see file metadata, access times and connection details.

After confirmation CFDeck merges complete accounts, including integration secrets, in an AES-GCM encrypted file called `CFDeck-v1.enc`. A separately generated 256-bit sync key stays in the local workspace. Keep a secure copy away from the encrypted file. Clipboard copies of this key are local and expire after 60 seconds. Proxy settings, write permissions, device keys and WebDAV credentials are excluded. Imported accounts start read-only, including conflicts resolved in favor of the remote copy.

An existing WebDAV file requires a strong ETag for conditional updates. Folder writes compare the previous bytes under file coordination. These checks cannot prevent a cloud provider from delivering an older snapshot or two devices from editing offline. Let the folder finish syncing before merging elsewhere. Removing an account or disabling sync retains existing remote copies. Revoke compromised tokens with their issuers and remove obsolete copies from cloud storage and its version history.

## Software updates

Automatic checks are off by default. A manual check or opting in contacts the public GitHub Releases API with an ephemeral session and the app proxy, without Cloudflare credentials or account information. Checks run at launch or on returning to the foreground. Downloads follow HTTPS redirects to GitHub release hosts only. The Mac installer requires a matching Ed25519 publisher signature over the version, size and SHA-256, and checks the disk again before mounting it read-only. It rejects downgrades and verifies the app's identifier, platform, version, arm64 executable and ad hoc code signature. It uses no privileged helper. A failed swap leaves the existing app in place. iOS and iPadOS downloads are checked against GitHub's SHA-256 and require device signing by the user.
