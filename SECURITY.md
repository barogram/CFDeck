# Security

Use [private vulnerability reporting](https://github.com/barogram/CFDeck/security/advisories/new) if enabled. Otherwise contact a maintainer privately. Keep credentials, private hostnames, account data and request bodies out of issues.

The workspace is stored as AES-GCM ciphertext in Application Support/CFDeck/accounts.enc. Its random key lives in device.key. The directory uses mode 0700 and files use 0600. iOS file protection is applied to the stored files. The directory is excluded from backup. There is no Keychain request or app passphrase.

Anyone who can read both files can decrypt them. Protect your login session and device. Losing the key makes the workspace unreadable. Keep a secure way to reissue your tokens. Imported JSON and shell variables remain under your control and may be plaintext.

Cloudflare and integration credentials are selected separately. API clients reject redirects. Use only trusted HTTPS origins and proxies. If you suspect disclosure, revoke keys at each provider before removing the local credentials.

Updates use preflight reads where possible. A concurrent change between verification and server acceptance can still race. Refresh after a timeout before retrying a mutation.
