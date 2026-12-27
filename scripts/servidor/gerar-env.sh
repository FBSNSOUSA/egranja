#!/bin/sh
# =============================================================
# Granjex - gera o .env de producao com segredos novos (SEU computador)
#   DOMINIO=granjex.com.br ACME_EMAIL=voce@exemplo.com sh scripts/servidor/gerar-env.sh
# Sem dominio ainda: DOMINIO=<ip-com-tracos>.sslip.io (ex.: 34-95-10-20.sslip.io)
#
# Grava em ~/.granjex/producao.env (FORA do repositorio, nunca versionar).
# Guarde uma copia segura desse arquivo: sem ele nao da para restaurar
# backups (as senhas do banco e a chave que cifra as chaves de IA estao nele).
# Nunca sobrescreve um arquivo existente: trocar os segredos de um banco
# em uso quebra o acesso aos dados.
# =============================================================
set -eu
: "${DOMINIO:?informe DOMINIO=granjex.com.br (ou <ip>.sslip.io)}"
: "${ACME_EMAIL:?informe ACME_EMAIL=e-mail para avisos do certificado HTTPS}"
SAIDA=${SAIDA:-$HOME/.granjex/producao.env}
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)

if [ -f "$SAIDA" ]; then
  echo "ja existe: $SAIDA (nao sobrescrevo; apague a mao se tiver certeza)" >&2
  exit 1
fi
command -v openssl >/dev/null || { echo "openssl nao encontrado" >&2; exit 1; }

s() { openssl rand -base64 48 | tr -d '/+=\n' | cut -c1-"${1:-40}"; }

# chave do Gemini do .env local, sem imprimir
GEMINI=""
if [ -f "$RAIZ/.env" ]; then
  GEMINI=$(sed -n 's/^GEMINI_API_KEY=//p' "$RAIZ/.env" | tail -1)
fi

mkdir -p "$(dirname "$SAIDA")"
umask 077
cat > "$SAIDA" <<ENV
# Granjex - producao. Gerado em $(date +%Y-%m-%d). NAO VERSIONAR.
DOMINIO=$DOMINIO
ACME_EMAIL=$ACME_EMAIL
# staging: sobe sem Asaas (faturas com a faixa "Ambiente de teste").
# production: exige ASAAS_API_KEY e ASAAS_API_URL de producao.
APP_ENV=staging
LOG_LEVEL=info
TZ=America/Sao_Paulo
BIND_ADDR=127.0.0.1

POSTGRES_DB=granjex
POSTGRES_USER=granjex
POSTGRES_PASSWORD=$(s 40)

JWT_SECRET=$(s 64)
AI_MASTER_KEY=$(openssl rand -base64 32)

MINIO_ROOT_USER=granjex-root
MINIO_ROOT_PASSWORD=$(s 40)
STORAGE_BUCKET=granjex-media
STORAGE_ACCESS_KEY=granjex-app
STORAGE_SECRET_KEY=$(s 40)

MQTT_BACKEND_USER=granjex-backend
MQTT_BACKEND_PASSWORD=$(s 40)
MQTT_TOPIC_PREFIX=granjex/

NTFY_PUBLISHER_USER=granjex-backend
NTFY_PUBLISHER_PASSWORD=$(s 40)
NTFY_AUTH_DEFAULT_ACCESS=deny-all

CLIMA_PROVEDOR=openmeteo
OPEN_METEO_API_KEY=

GEMINI_API_KEY=$GEMINI
GEMINI_MODEL=gemini-3-flash-preview

# e-mail de producao (vazio = nao envia; "esqueci a senha" fica indisponivel)
SMTP_HOST=
SMTP_PORT=587
SMTP_USER=
SMTP_PASS=
SMTP_FROM=Granjex <nao-responda@$DOMINIO>

# cobranca: vazio = gateway de teste. Token do webhook sempre secreto.
ASAAS_API_URL=https://api-sandbox.asaas.com/v3
ASAAS_API_KEY=
ASAAS_WEBHOOK_TOKEN=$(s 40)

# IA de campo local desligada (economiza memoria); o app usa o Gemini
COMPOSE_PROFILES=
INFERENCE_URL=
ENV

echo "gerado: $SAIDA"
[ -n "$GEMINI" ] && echo "chave do Gemini copiada do .env local" || echo "AVISO: sem GEMINI_API_KEY (a IA fica sem provedor)"
echo "Proximo passo: SERVIDOR=granjex@<ip> sh scripts/servidor/deploy.sh"
