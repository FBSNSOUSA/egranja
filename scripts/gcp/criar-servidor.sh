#!/bin/sh
# =============================================================
# Granjex - cria o servidor no Google Cloud (roda no SEU computador)
# -------------------------------------------------------------
# Pre-requisito: gcloud instalado e logado (gcloud auth login).
#   PROJETO=meu-projeto sh scripts/gcp/criar-servidor.sh
# Variaveis opcionais:
#   REGIAO=southamerica-east1  ZONA=southamerica-east1-b
#   MAQUINA=e2-standard-2 (2 vCPU, 8 GB)  DISCO_GB=50
#   NOME=granjex-prod  USUARIO=granjex
#   CHAVE_SSH=~/.ssh/id_ed25519_egranja_vps.pub
# Idempotente: o que ja existe e reaproveitado.
# =============================================================
set -eu
: "${PROJETO:?informe PROJETO=<id do projeto no Google Cloud>}"
REGIAO=${REGIAO:-southamerica-east1}
ZONA=${ZONA:-southamerica-east1-b}
MAQUINA=${MAQUINA:-e2-standard-2}
DISCO_GB=${DISCO_GB:-50}
NOME=${NOME:-granjex-prod}
USUARIO=${USUARIO:-granjex}
CHAVE_SSH=${CHAVE_SSH:-$HOME/.ssh/id_ed25519_egranja_vps.pub}

[ -f "$CHAVE_SSH" ] || { echo "chave publica nao encontrada: $CHAVE_SSH" >&2; exit 1; }
g() { gcloud --project "$PROJETO" --quiet "$@"; }

echo "==> ativando a API do Compute Engine (pode levar 1 minuto)"
g services enable compute.googleapis.com

echo "==> IP fixo"
if ! g compute addresses describe "$NOME-ip" --region "$REGIAO" >/dev/null 2>&1; then
  g compute addresses create "$NOME-ip" --region "$REGIAO" --network-tier STANDARD
fi
IP=$(g compute addresses describe "$NOME-ip" --region "$REGIAO" --format='value(address)')

echo "==> firewall (HTTP e HTTPS; o SSH ja vem liberado na rede padrao)"
if ! g compute firewall-rules describe granjex-web >/dev/null 2>&1; then
  g compute firewall-rules create granjex-web --network default --direction INGRESS \
    --allow tcp:80,tcp:443,udp:443 --target-tags granjex-web --source-ranges 0.0.0.0/0
fi

echo "==> maquina $MAQUINA em $ZONA"
if ! g compute instances describe "$NOME" --zone "$ZONA" >/dev/null 2>&1; then
  printf '%s:%s\n' "$USUARIO" "$(cat "$CHAVE_SSH")" > "${TMPDIR:-/tmp}/granjex-ssh-keys"
  g compute instances create "$NOME" --zone "$ZONA" --machine-type "$MAQUINA" \
    --image-family ubuntu-2404-lts-amd64 --image-project ubuntu-os-cloud \
    --boot-disk-size "${DISCO_GB}GB" --boot-disk-type pd-balanced \
    --address "$IP" --network-tier STANDARD --tags granjex-web \
    --metadata-from-file ssh-keys="${TMPDIR:-/tmp}/granjex-ssh-keys"
  rm -f "${TMPDIR:-/tmp}/granjex-ssh-keys"
fi

echo
echo "Servidor pronto: $IP  (usuario $USUARIO)"
echo "Proximo passo:  SERVIDOR=$USUARIO@$IP sh scripts/servidor/preparar.sh"
