#!/usr/bin/env bash
#
# bootstrap.sh — zero-Ansible fallback bootstrap for an Ubuntu 22.04 VPS.
#
# Usage (run as root on a fresh VPS):
#   curl -fsSL https://raw.githubusercontent.com/<you>/aiops-vps-kit/main/bash/bootstrap.sh \
#     | TAILSCALE_AUTHKEY=tskey-xxx \
#       DEPLOY_USER=eric \
#       DEPLOY_SSH_KEY="ssh-ed25519 AAAA..." \
#       bash
#
# Idempotent — safe to re-run.

set -euo pipefail

: "${TAILSCALE_AUTHKEY:?TAILSCALE_AUTHKEY required}"
: "${DEPLOY_USER:=deploy}"
: "${DEPLOY_SSH_KEY:?DEPLOY_SSH_KEY required}"

log() { printf "\n\033[1;34m▶ %s\033[0m\n" "$*"; }

log "Updating apt"
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" upgrade

log "Installing baseline packages"
apt-get -y install \
    ca-certificates curl gnupg ufw fail2ban unattended-upgrades \
    software-properties-common git jq

log "Creating deploy user $DEPLOY_USER"
if ! id -u "$DEPLOY_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash -G sudo "$DEPLOY_USER"
fi
install -d -m 700 -o "$DEPLOY_USER" -g "$DEPLOY_USER" "/home/$DEPLOY_USER/.ssh"
echo "$DEPLOY_SSH_KEY" > "/home/$DEPLOY_USER/.ssh/authorized_keys"
chmod 600 "/home/$DEPLOY_USER/.ssh/authorized_keys"
chown "$DEPLOY_USER:$DEPLOY_USER" "/home/$DEPLOY_USER/.ssh/authorized_keys"
echo "$DEPLOY_USER ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/$DEPLOY_USER"
chmod 440 "/etc/sudoers.d/$DEPLOY_USER"

log "Hardening SSH"
sed -i \
    -e 's/^#\?PermitRootLogin.*/PermitRootLogin no/' \
    -e 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' \
    -e 's/^#\?ChallengeResponseAuthentication.*/ChallengeResponseAuthentication no/' \
    /etc/ssh/sshd_config
systemctl reload ssh

log "Configuring firewall"
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment 'ssh (replaced by tailscale ssh later)'
ufw allow 80/tcp comment 'http (caddy redirect)'
ufw allow 443/tcp comment 'https'
ufw --force enable

log "Enabling unattended security upgrades"
dpkg-reconfigure -f noninteractive unattended-upgrades

log "Installing Tailscale"
if ! command -v tailscale >/dev/null 2>&1; then
    curl -fsSL https://tailscale.com/install.sh | sh
fi
tailscale up --authkey="$TAILSCALE_AUTHKEY" --ssh --hostname="$(hostname)"

log "Installing Docker"
if ! command -v docker >/dev/null 2>&1; then
    curl -fsSL https://get.docker.com | sh
fi
usermod -aG docker "$DEPLOY_USER"

log "Adding 2 GB swap (helps small VPS instances)"
if ! swapon --show | grep -q "/swapfile"; then
    fallocate -l 2G /swapfile
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    echo "/swapfile none swap sw 0 0" >> /etc/fstab
fi

log "Done. Bring the box onto your tailnet, then run:"
echo "    sudo -iu $DEPLOY_USER"
echo "    git clone https://github.com/<you>/aiops-vps-kit.git"
echo "    cd aiops-vps-kit/compose && docker compose up -d"
