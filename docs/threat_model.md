# Threat model

Short and honest — this is a small ops box, not a bank. Aim is "boring,
hard to footgun".

## Assets
1. n8n credential store (Shopify, GHL, Slack, Monday tokens).
2. Postgres data (workflow execution history including payloads).
3. Customer data flowing through workflows (lead PII, order details).
4. SSH access to the VPS itself.

## Trust boundaries
- **Public internet → Caddy.** Only `/webhook/*` and `/healthz` exposed.
  All other paths return 404. WebSocket and admin paths are not exposed.
- **Tailscale → n8n admin UI.** Identity-based; only members of the
  `aiops-admins` tailnet ACL group can hit port 5678.
- **n8n → vendor APIs.** Outbound only, over TLS, per-credential tokens
  scoped to the minimum needed.

## Mitigations in place
- SSH keyless / Tailscale SSH only; password auth disabled.
- `ufw` deny-by-default; explicit allow on 22 (kept temporarily) /80 /443.
- `fail2ban` on sshd.
- `unattended-upgrades` for security patches.
- TLS via Caddy + Let's Encrypt, HSTS by default.
- `N8N_BASIC_AUTH_ACTIVE=true` so even on tailnet a stolen device needs a
  second factor.
- Postgres password and `N8N_ENCRYPTION_KEY` are random, 24+ chars,
  rotated when staff turn over.
- Nightly backups encrypted at rest; retention 14 days local + 30 days
  remote.
- Per-workflow credentials — no shared "master" Shopify token.

## Known gaps
- No SIEM. Caddy + n8n logs ship to stdout; pull to a real aggregator
  before this scales beyond a handful of clients.
- No automated rotation of vendor tokens; tracked in a calendar reminder.
- Tailscale ACLs default to "tag-based"; a misconfigured tag could expose
  the admin UI broadly. Reviewed quarterly.
