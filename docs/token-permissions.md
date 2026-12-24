# Credentials and permissions

Use [Cloudflare API tokens](https://developers.cloudflare.com/fundamentals/api/get-started/create-token/) with the smallest resource set you need. Choose only the account and zones you intend to manage. The [permission reference](https://developers.cloudflare.com/fundamentals/api/reference/permissions/) and each endpoint's accepted permissions are authoritative.

| Workflow | Access to grant |
| --- | --- |
| Site discovery and DNS | Zone Read, DNS Read. Add DNS Edit to change records. Site creation, pause and removal need Zone Edit |
| Certificates and SSL | Zone Settings and SSL and Certificates access. Origin CA endpoints may have separate restrictions |
| Registrar and redirects | Registrar access for registrations. List and Redirect Rules access for account lists and the redirect ruleset |
| Tunnel | Cloudflare Tunnel read or write, plus private network route and virtual network access as needed. Removal checks Zone, DNS and Access reads. Creating a hostname requires DNS Edit |
| Access | Access Applications and Policies for the selected account |
| R2 | Workers R2 Storage for bucket administration. Create [R2 S3 credentials](https://developers.cloudflare.com/r2/api/s3/tokens/) separately for objects |
| Email Routing | Email Routing Rules and Email Routing Addresses. Zone read for ownership checks and DNS access to inspect and change mail delivery |
| Workers and Pages | Workers Scripts, Workers Routes for zone routes, Workers R2 Storage only if needed, and Cloudflare Pages for projects |
| AI | AI Gateway, Workers AI and Account Analytics for usage. Inference and some configuration changes can incur provider charges |

A default token can cover several services. Add a dedicated token to override the default for selected products. A permission error never retries a write with another token. The local write switch restricts the app and cannot give a token additional Cloudflare permissions. Verification checks token status, not every product permission.

## Optional connections

- [Tailscale](https://tailscale.com/kb/1101/api) uses its own API key and tailnet. Route approval changes the full approved set. Keep any routes you still need.
- [Headscale](https://headscale.net/stable/ref/api/) uses your server's HTTPS origin and API key. Check that your server exposes the expected v1 API.
- [Pangolin](https://docs.pangolin.net/) uses the integration API origin, organization ID and key. Server versions may expose different endpoints. Enter the origin without a path.
- [Resend](https://resend.com/docs/api-reference/introduction) uses its own sending key and authorized sender. Supply observation and schedule management keys for those actions.

CFDeck never configures a system VPN interface. Register new devices in the network client's own app.
