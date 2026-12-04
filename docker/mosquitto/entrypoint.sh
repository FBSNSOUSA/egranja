#!/bin/sh
# =============================================================
# eGranja - entrypoint do Mosquitto  [SEC-007, IOT-002, IOT-010, D16, D45]
#
# Autenticacao e ACL pelo plugin dynamic-security (OSS, EPL-2.0, ja vem na
# imagem oficial). Os gateways sao cadastrados DINAMICAMENTE pelo backend
# (POST /api/v1/galpoes/:id/iot/gateways), que cria um cliente e um papel por
# gateway via $CONTROL/dynamic-security/v1, sem reiniciar o broker.
#
# Na primeira subida (volume vazio) este script cria
#   /mosquitto/data/dynamic-security.json
# com o usuario do backend (admin do dynsec) e, se definido, o gateway de dev.
# O arquivo fica no volume mosquitto_data: os gateways sobrevivem a reinicios.
# Trocou MQTT_BACKEND_PASSWORD depois? Apague o volume (make down-v) ou use
#   mosquitto_ctrl -u <user> -P <senha-antiga> dynsec setClientPassword ...
#
# Variaveis:
#   MQTT_BACKEND_USER / MQTT_BACKEND_PASSWORD          (obrigatorias)
#   MQTT_DEV_GATEWAY_USER / MQTT_DEV_GATEWAY_PASSWORD  (opcionais; gateway de teste)
#   MQTT_DEV_GATEWAY_GALPAO                            (UUID do galpao do gateway de dev)
#   MQTT_TOPIC_PREFIX                                  (padrao egranja/)
#
# Contrato de topicos:
#   egranja/<galpao_id>/leituras   leituras agregadas (JSON) publicadas pelo gateway
#   egranja/<galpao_id>/<sensor>   leitura de um sensor (numero ou JSON)
#   egranja/<galpao_id>/cmd/#      comandos do backend para o gateway
# =============================================================
set -eu

: "${MQTT_BACKEND_USER:?defina MQTT_BACKEND_USER no .env}"
: "${MQTT_BACKEND_PASSWORD:?defina MQTT_BACKEND_PASSWORD no .env}"
PREFIX="${MQTT_TOPIC_PREFIX:-egranja/}"

DATA=/mosquitto/data
CFG="$DATA/dynamic-security.json"
mkdir -p "$DATA" /mosquitto/run
umask 077

ctrl() {
  mosquitto_ctrl -h 127.0.0.1 -p 1883 -u "$MQTT_BACKEND_USER" -P "$MQTT_BACKEND_PASSWORD" dynsec "$@"
}

primeira=0
if [ ! -f "$CFG" ]; then
  mosquitto_ctrl dynsec init "$CFG" "$MQTT_BACKEND_USER" "$MQTT_BACKEND_PASSWORD" >/dev/null
  primeira=1
  echo "dynamic-security: configuracao criada com o usuario $MQTT_BACKEND_USER"
fi
chown -R mosquitto:mosquitto "$DATA" /mosquitto/run

/usr/sbin/mosquitto -c /mosquitto/config/mosquitto.conf &
PID=$!
trap 'kill -TERM $PID 2>/dev/null' TERM INT

# espera o broker aceitar o usuario do backend
i=0
until ctrl getDefaultACLAccess >/dev/null 2>&1; do
  i=$((i+1))
  if [ $i -gt 30 ]; then
    echo "AVISO: o usuario $MQTT_BACKEND_USER nao autentica no dynamic-security."
    echo "       Se a senha mudou, apague o volume mosquitto_data (make down-v)."
    break
  fi
  sleep 1
done

if [ "$primeira" = 1 ]; then
  # Papel do backend: alem do admin do dynsec (le tudo), publica comandos.
  ctrl createRole egranja-backend >/dev/null
  ctrl addRoleACL egranja-backend publishClientSend "${PREFIX}+/cmd/#" allow >/dev/null
  ctrl addClientRole "$MQTT_BACKEND_USER" egranja-backend >/dev/null
  echo "dynamic-security: papel egranja-backend criado"
fi

# Gateway de desenvolvimento (opcional, idempotente).
if [ -n "${MQTT_DEV_GATEWAY_USER:-}" ] && [ -n "${MQTT_DEV_GATEWAY_PASSWORD:-}" ]; then
  # mosquitto_ctrl sai com 0 mesmo em erro: confere o texto.
  if ctrl getClient "$MQTT_DEV_GATEWAY_USER" 2>&1 | grep -q "not found"; then
    GAL="${MQTT_DEV_GATEWAY_GALPAO:-+}"
    ctrl createRole "role-$MQTT_DEV_GATEWAY_USER" >/dev/null 2>&1 || true
    ctrl addRoleACL "role-$MQTT_DEV_GATEWAY_USER" publishClientSend "${PREFIX}${GAL}/#" allow >/dev/null
    ctrl addRoleACL "role-$MQTT_DEV_GATEWAY_USER" subscribePattern "${PREFIX}${GAL}/cmd/#" allow >/dev/null
    ctrl createClient "$MQTT_DEV_GATEWAY_USER" -p "$MQTT_DEV_GATEWAY_PASSWORD" >/dev/null
    ctrl addClientRole "$MQTT_DEV_GATEWAY_USER" "role-$MQTT_DEV_GATEWAY_USER" >/dev/null
    echo "gateway de desenvolvimento habilitado: $MQTT_DEV_GATEWAY_USER (galpao: $GAL)"
  fi
fi

wait $PID
