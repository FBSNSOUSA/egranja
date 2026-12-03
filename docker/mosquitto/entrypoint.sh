#!/bin/sh
# =============================================================
# eGranja - entrypoint do Mosquitto  [SEC-007, IOT-002, D16]
# Gera, a cada subida, o arquivo de senhas e a ACL a partir do ambiente.
# Nada disso e versionado: as credenciais vem do .env da raiz.
#
# Variaveis:
#   MQTT_BACKEND_USER / MQTT_BACKEND_PASSWORD   (obrigatorias)
#   MQTT_DEV_GATEWAY_USER / MQTT_DEV_GATEWAY_PASSWORD (opcionais; gateway de teste)
#
# Modelo de topicos (compativel com o backend atual):
#   egranja/<galpao_id>/<sensor>/sensors   -> leituras publicadas pelo gateway
#   egranja/<galpao_id>/cmd/#              -> comandos do backend para o gateway
# O username do gateway e o proprio <galpao_id>; o padrao %u da ACL impede
# que um gateway publique em galpao alheio.
# Credenciais por gateway emitidas pelo cadastro (P2-C) devem usar o plugin
# dynamic-security do Mosquitto; este arquivo cobre o backend e o dev.
# =============================================================
set -eu

: "${MQTT_BACKEND_USER:?defina MQTT_BACKEND_USER no .env}"
: "${MQTT_BACKEND_PASSWORD:?defina MQTT_BACKEND_PASSWORD no .env}"

RUN_DIR=/mosquitto/run
mkdir -p "$RUN_DIR"
umask 077

PASSWD="$RUN_DIR/passwd"
ACL="$RUN_DIR/acl"
rm -f "$PASSWD" "$ACL"
touch "$PASSWD"

mosquitto_passwd -b "$PASSWD" "$MQTT_BACKEND_USER" "$MQTT_BACKEND_PASSWORD"

{
  echo "# gerado por entrypoint.sh - nao editar"
  echo "user $MQTT_BACKEND_USER"
  echo "topic read egranja/#"
  echo "topic write egranja/+/cmd/#"
  echo "topic read \$SYS/#"
  echo ""
} > "$ACL"

if [ -n "${MQTT_DEV_GATEWAY_USER:-}" ] && [ -n "${MQTT_DEV_GATEWAY_PASSWORD:-}" ]; then
  mosquitto_passwd -b "$PASSWD" "$MQTT_DEV_GATEWAY_USER" "$MQTT_DEV_GATEWAY_PASSWORD"
  echo "gateway de desenvolvimento habilitado: $MQTT_DEV_GATEWAY_USER"
fi

{
  echo "# gateways: username = galpao_id; so escreve no proprio galpao"
  echo "pattern write egranja/%u/#"
  echo "pattern read egranja/%u/cmd/#"
} >> "$ACL"

chown -R mosquitto:mosquitto "$RUN_DIR" /mosquitto/data
chmod 0700 "$PASSWD" "$ACL"

exec /usr/sbin/mosquitto -c /mosquitto/config/mosquitto.conf
