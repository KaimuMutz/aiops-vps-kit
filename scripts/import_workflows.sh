#!/usr/bin/env bash
# Import every workflow JSON in workflows/ into the n8n instance running on
# the given Tailscale IP. Uses the n8n CLI inside the container.
#
# Usage:
#   ./scripts/import_workflows.sh <vps-tailscale-ip>
#
# Requires: ssh access to the VPS (over Tailscale), and the deploy user
# being in the docker group.

set -euo pipefail

VPS="${1:?Tailscale IP or hostname of the n8n VPS required}"
SSH_USER="${SSH_USER:-eric}"
WORKFLOW_DIR="$(dirname "$0")/../workflows"

for f in "$WORKFLOW_DIR"/*.json; do
  echo "▶ importing $(basename "$f")"
  scp "$f" "$SSH_USER@$VPS:/tmp/"
  ssh "$SSH_USER@$VPS" \
    "docker compose -f ~/aiops-vps-kit/compose/docker-compose.yml exec -T n8n \
       n8n import:workflow --input=/tmp/$(basename "$f")"
done

echo "✓ done"
