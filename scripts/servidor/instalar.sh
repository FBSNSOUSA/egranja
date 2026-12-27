#!/bin/sh
# =============================================================
# Granjex - prepara um Ubuntu 24.04 novo (roda NO SERVIDOR, como root)
# Chamado pelo preparar.sh. Idempotente.
# - Docker + Compose, firewall (22, 80, 443), swap de 4 GB,
#   atualizacoes de seguranca automaticas, fuso de Sao Paulo,
#   pastas /opt/granjex e backup diario as 03:30.
# =============================================================
set -eu
export DEBIAN_FRONTEND=noninteractive

echo "==> pacotes"
apt-get update -qq
apt-get install -y -qq ca-certificates curl ufw unattended-upgrades rclone >/dev/null
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  . /etc/os-release
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin >/dev/null
fi
systemctl enable --now docker >/dev/null

echo "==> fuso horario"
timedatectl set-timezone America/Sao_Paulo

echo "==> swap de 4 GB (o build do app web usa bastante memoria)"
if ! swapon --show | grep -q /swapfile; then
  fallocate -l 4G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
sysctl -q vm.swappiness=10
grep -q '^vm.swappiness' /etc/sysctl.conf || echo 'vm.swappiness=10' >> /etc/sysctl.conf

echo "==> firewall"
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow 22/tcp >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw allow 443/udp >/dev/null
ufw --force enable >/dev/null

echo "==> atualizacoes de seguranca automaticas"
dpkg-reconfigure -f noninteractive unattended-upgrades >/dev/null

echo "==> pastas"
install -d -m 0750 /opt/granjex /opt/granjex/releases /opt/granjex/backups /opt/granjex/bin

echo "==> backup diario (03:30)"
cat > /etc/cron.d/granjex-backup <<'CRON'
30 3 * * * root /opt/granjex/bin/backup.sh >> /var/log/granjex-backup.log 2>&1
CRON

echo "servidor preparado"
