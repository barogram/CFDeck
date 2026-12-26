# Credentials and permissions

Use [Cloudflare API tokens](https://developers.cloudflare.com/fundamentals/api/get-started/create-token/) with the smallest resource set you need. Choose only the account and zones you intend to manage. The [permission reference](https://developers.cloudflare.com/fundamentals/api/reference/permissions/) and each endpoint's accepted permissions are authoritative.

| Workflow | Access to grant |
| --- | --- |
| Overview | Zone Analytics Read for HTTP traffic on each selected domain. Account Analytics Read for Workers metrics. Resource summaries use the corresponding product's read permission |
| Site discovery and DNS | Zone Read, DNS Read. Add DNS Edit to change records. Site creation, pause and removal need Zone Edit |
| Certificates and SSL | Zone Settings and SSL and Certificates access. [Origin CA requests](https://developers.cloudflare.com/api/ssl/origin-ca-certificates/methods/create/) also require Zone Read in CFDeck to verify the selected account and domain |
| Domains & sites | Registrar Domains Read for registrations, [suggestions](https://developers.cloudflare.com/api/registrar/registrations/methods/search/) and [availability checks](https://developers.cloudflare.com/api/registrar/registrations/methods/check/). Changing auto-renewal requires write access. Optional Intel Read and account access on the Registrar token allow [WHOIS lookups](https://developers.cloudflare.com/api/intel/whois/methods/get/) for unmatched sites |
| Redirects | List and Redirect Rules access for account lists and the redirect ruleset |
| Tunnel | Cloudflare Tunnel read or write, plus private network route and virtual network access as needed. Removal checks Zone, DNS and Access reads. Creating a hostname requires DNS Edit |
| Private hostname routes | Cloudflare One Networks Read or Cloudflare Tunnel Read. Use the corresponding Write scope for [route changes](https://developers.cloudflare.com/api/network/routes/hostname/methods/edit/). Grant Tunnel Read to populate the tunnel picker |
| Access | Access Applications and Policies for the selected account. [Service tokens](https://developers.cloudflare.com/api/zero-trust/access/service-tokens/) require Access: Service Tokens Read or Write. Rotation changes the credential used by protected clients |
| R2 | Workers R2 Storage for bucket administration. Create [R2 S3 credentials](https://developers.cloudflare.com/r2/api/s3/tokens/) separately for objects |
| Email Routing | Zone Read on the email token for the domain list and ownership checks. Zone Settings Read for [routing status](https://developers.cloudflare.com/api/email-routing/settings/methods/get/), Email Routing Rules Read for rules and catch-all, Email Routing Addresses Read for destinations. Add corresponding write permissions and DNS access to change mail delivery |
| Workers and Pages | Workers Scripts Read or Write for Worker settings and versions. Workers Routes for zone routes. Cloudflare Pages Read or Write for projects and bindings |
| AI | AI Gateway, Workers AI and Account Analytics for usage. Inference and some configuration changes can incur provider charges |

Select **+** or **Read-only on this device** to review the credential and the services that share it. **Allow resource changes** enables local writes for all services using this credential. Turn it off in **Settings → account → credential**. R2 bucket rules use a Cloudflare API token. File uploads use the separate R2 S3 connection.

A default token can cover several services. Add a dedicated token to override the default for selected products. A permission error never retries a write with another token. The local write switch restricts the app and cannot give a token additional Cloudflare permissions. Verification checks token status, not every product permission.

## Cloudflare token management

Turn on **Settings → Show API token management**. Opening this section reads the token inventory from Cloudflare. Removing a credential in local account settings affects only this device. Deleting a cloud token revokes it for every client.

| Owner | List and inspect | Create, edit, disable, roll or delete |
| --- | --- | --- |
| Account | Account API Tokens Read or Write | Account API Tokens Write, subject to [account membership](https://developers.cloudflare.com/fundamentals/api/get-started/account-owned-tokens/) |
| User | API Tokens Read or Write | Use the [Create additional tokens template](https://developers.cloudflare.com/fundamentals/api/how-to/create-via-api/) in the Cloudflare dashboard for a dedicated management credential |

To separate credentials, assign **Account API Tokens** or **User API Tokens** to a dedicated local token. Enable changes on that credential only when needed. The two inventories can have different permissions. A 403 on one does not block the other.

1. Choose the owner. Account tokens apply to that account. A user token can span accounts and reference the signed-in user.
2. Select permission groups and resources for each allow or deny rule. Cloudflare determines which groups you can grant. Use Zone Read to load site names or enter zone IDs. User Details Read is needed to fetch your own user ID. Only use the current user's ID for User rules.
3. New tokens default to 30 days. Check activation, expiration, client IP ranges and the full policy preview before confirming. Specialized resources outside the three supported scopes must be edited in the dashboard.
4. Save the new secret immediately. CFDeck does not store it automatically. Copy uses the local clipboard with a 60-second expiration. [Rolling the secret](https://developers.cloudflare.com/fundamentals/api/how-to/roll-token/) invalidates the old one immediately. Update all clients. Use a separate credential to change the token managing the current connection.

## Optional connections

For object transfers, configure the R2 access key ID and secret access key for the intended bucket. Bucket policies and public access use the account API token.

- [Tailscale](https://tailscale.com/kb/1101/api) uses its own API key and tailnet. Route approval changes the full approved set. Keep any routes you still need.
- [Headscale](https://headscale.net/stable/ref/api/) uses your server's HTTPS origin and API key. Check that your server exposes the expected v1 API.
- [Pangolin](https://docs.pangolin.net/) uses the integration API origin, organization ID and key. Server versions may expose different endpoints. Enter the origin without a path.
- [Resend](https://resend.com/docs/api-reference/introduction) uses its own sending key and authorized sender. Supply observation and schedule management keys for those actions.

CFDeck never configures a system VPN interface. Register new devices in the network client's own app.
