# Runbook — aiops-vps-kit

## Daily

- `tailscale status` (from your laptop) → all client VPS nodes "Active".
- Open `https://<tailscale-ip>:5678` for each VPS, confirm n8n executions
  list shows green for the scheduled workflows from the last 24h.
- Slack `#daily-sales` should have an entry at 08:00 client TZ.

## Weekly

- Confirm last 7 backup files exist in the S3 bucket: `rclone ls
  $BACKUP_REMOTE/$(hostname)/` should show 7 dumps.
- Rotate any access tokens whose `last_rotated_at` is > 90 days.

## Common incidents

### "n8n is unreachable on the public webhook URL"
- `ssh` over Tailscale, `docker compose ps` — is `caddy` healthy?
- `docker compose logs caddy --tail=100` — TLS issuance errors usually mean
  DNS hasn't propagated yet.
- Webhook 404s with caddy healthy: check the Caddyfile `@webhook` matcher
  hasn't drifted out of sync with n8n's webhook path.

### "A workflow is failing on the Shopify node"
- Open the failing execution in n8n; inspect the response body.
- 401 → token expired or scopes missing. Rotate via Shopify admin custom
  app, update credential in n8n.
- 429 → rate limited. The Shopify node retries automatically; if persistent,
  reduce `limit` per page or add a Wait node.

### "n8n container OOMs"
- Add swap (already provisioned at 2 GB) and check `free -h`.
- For workflows that pull > 5k orders, paginate explicitly with the
  `getNextPage` option rather than `returnAll: true`.

### "Restoring from backup"
```bash
gunzip -c /var/backups/n8n-<stamp>.sql.gz \
  | docker compose exec -T postgres psql -U n8n -d n8n
docker compose restart n8n
```
After restore, n8n credentials are encrypted with `N8N_ENCRYPTION_KEY` —
make sure the same key is in `.env` before starting.
