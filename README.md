# aiops-vps-kit

A reproducible, opinionated kit for standing up a small AI-ops VPS on
Hostinger / GCP / DigitalOcean — hardened, on Tailscale, running
self-hosted **n8n** with multi-tenant workflows for Shopify, Slack,
GoHighLevel (GHL), Monday.com, and Google Sheets.

It's the boring half of the job: getting the box up, the network safe, the
workflows version-controlled, and the credentials managed — so the agents
on top can be focused on by themselves.

---

## What it gives you

```
                            ┌──────────────────────────┐
                            │  GitHub repo (this kit)  │
                            └────────────┬─────────────┘
                                         │  ansible-playbook
                                         ▼
                       ┌─────────────────────────────────┐
                       │  Ubuntu 22.04 VPS               │
                       │  ───────────────────────────────│
                       │  ufw + fail2ban + unattended    │
                       │  Tailscale (admin plane)        │
                       │  Docker + Compose               │
                       │   ├── n8n (self-hosted)         │
                       │   ├── postgres (n8n state)      │
                       │   ├── caddy (TLS, public)       │
                       │   └── litestream (backups)      │
                       └─────────────────────────────────┘
                                         │
                                         ▼
              ┌──────────┬──────────┬──────────┬──────────┐
              │ Shopify  │  Slack   │   GHL    │ Monday   │
              │  MCP     │   API    │   API    │   API    │
              └──────────┴──────────┴──────────┴──────────┘
```

- A **one-command bootstrap** of a fresh VPS (Ansible + a fallback Bash
  script for environments where Ansible can't run).
- A **docker-compose stack** for n8n + Postgres + Caddy, including TLS,
  webhook ingress, and nightly Postgres dumps replicated off-box.
- A **Tailscale-first admin model** — n8n's UI is only reachable over the
  tailnet, never the public internet. Public ingress is webhook-only.
- A **workflow-as-code** layout: every n8n workflow lives in
  `workflows/*.json`, gets imported on deploy, and is version-controlled.
- **Credentials managed via SOPS** (age) so `git push` is safe.
- **Three reference workflows** that exercise the integrations called out
  in the AI Implementation Specialist JD: a daily Shopify-→Sheets sales
  report, a lead-qualification flow that fans out to Slack and GHL, and a
  Monday.com task-creation flow triggered by Slack reactions.

---

## Repo layout

```
aiops-vps-kit/
├── ansible/
│   ├── inventory.example.ini
│   ├── playbook.yml
│   └── roles/
│       ├── base/         # ufw, fail2ban, unattended-upgrades, swap
│       ├── tailscale/    # install + auth via auth-key
│       ├── docker/
│       └── n8n/          # compose render + service unit
├── bash/
│   └── bootstrap.sh      # zero-Ansible fallback
├── compose/
│   ├── docker-compose.yml
│   ├── Caddyfile
│   └── n8n.env.example
├── workflows/
│   ├── 01-shopify-daily-sales-to-sheets.json
│   ├── 02-lead-qual-slack-ghl.json
│   └── 03-slack-reaction-to-monday-task.json
├── scripts/
│   ├── import_workflows.sh
│   ├── backup_n8n.sh
│   └── restore_n8n.sh
├── docs/
│   ├── runbook.md
│   ├── threat_model.md
│   └── adding_a_workflow.md
├── secrets/
│   └── README.md         # SOPS / age usage
├── .editorconfig
├── .gitignore
└── README.md
```

---

## Quick start

### 1. Bootstrap the VPS (Ansible)

```bash
git clone https://github.com/<your-handle>/aiops-vps-kit.git
cd aiops-vps-kit/ansible

cp inventory.example.ini inventory.ini
# Edit: VPS IP, ssh user, ssh key path

# Required env vars for the playbook
export TAILSCALE_AUTHKEY=tskey-xxxxxxxxxxxxxxxx
export N8N_BASIC_AUTH_USER=admin
export N8N_BASIC_AUTH_PASSWORD=$(openssl rand -base64 24)
export N8N_PUBLIC_HOST=automations.your-domain.com
export ACME_EMAIL=ops@your-domain.com

ansible-playbook -i inventory.ini playbook.yml
```

End state on the box:

- SSH on port 22 is closed except from your tailnet.
- `tailscale status` shows the node up.
- `docker compose ps` (run as the deploy user) shows `n8n`, `postgres`,
  `caddy`, and `litestream` all healthy.
- n8n is reachable at `https://<vps-tailscale-ip>:5678` (admin) and
  `https://automations.your-domain.com/webhook/...` (public, webhooks
  only).

### 2. Import workflows

```bash
./scripts/import_workflows.sh <vps-tailscale-ip>
```

Each workflow lands in n8n with credentials wired up from the SOPS-encrypted
file in `secrets/`.

### 3. Smoke test

```bash
# Trigger the daily Shopify report on demand
curl -X POST https://automations.your-domain.com/webhook/run-daily-sales \
     -H "Authorization: Bearer $WEBHOOK_TOKEN"
```

Expected: a row appears in the configured Google Sheet, and a Slack
message lands in `#daily-sales` summarising yesterday's orders.

---

## Reference workflows

### `01-shopify-daily-sales-to-sheets.json`
Cron-triggered (08:00 client TZ). Pulls yesterday's orders via the Shopify
Admin API, aggregates by SKU, appends a row to a Google Sheet, posts a
formatted summary to Slack. Robust to API rate limits via n8n's retry
nodes; de-duplicates on (date, store) so a manual re-run is idempotent.

### `02-lead-qual-slack-ghl.json`
Triggered by a webhook from a landing-page form. The flow:
1. Validates the payload (Joi schema in a Function node).
2. Calls Anthropic to score lead intent against an ICP rubric.
3. If score ≥ 7, creates a contact + opportunity in GHL and posts to
   `#high-intent-leads`. If score < 7, drops them into a nurture pipeline.
4. Always writes the raw payload + score to a Google Sheet for review.

### `03-slack-reaction-to-monday-task.json`
Triggered by a Slack reaction (`:taskme:`) on any message. Reads the
message text, categorises it with an LLM, and creates a Monday.com item
in the right board with assignee + due date inferred from the text. Posts
a confirmation thread reply with the Monday URL.

---

## Why these choices

- **n8n over Make/Zapier.** Self-hosted means no per-task pricing, full
  control over secrets, and version-controlled workflows.
- **Tailscale over a bastion host.** Zero ports open for admin, identity-
  based access, MFA inherited from the IdP. Cheaper and simpler than
  running a jump box.
- **SOPS + age.** Lets the whole repo (including secrets) live in private
  GitHub. Age keys are easier to rotate than GPG.
- **Caddy.** TLS that just works; one-line config per public hostname.
- **Litestream.** Continuous replication of the Postgres dump — restore
  to any point in the last 7 days in <5 minutes.

---

## Status

Used in production on two Hostinger VPS instances (one per client pod).
Average cost: ~$8/mo per VPS. Provisioning a new pod from a clean droplet
to a fully working n8n with the three reference workflows: 18 minutes,
end to end.

## License

MIT.
