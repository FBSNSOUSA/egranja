#!/bin/sh
# =============================================================
# eGranja - cria/atualiza o usuario publicador do ntfy  [D42]
# Roda uma vez por subida (servico ntfy-setup), no mesmo volume do ntfy.
# O ntfy sobe com NTFY_AUTH_DEFAULT_ACCESS (padrao deny-all): sem esse
# usuario, ninguem publica. O backend usa NTFY_USER / NTFY_PASSWORD.
# =============================================================
set -eu
: "${NTFY_PUBLISHER_USER:?defina NTFY_PUBLISHER_USER no .env}"
: "${NTFY_PUBLISHER_PASSWORD:?defina NTFY_PUBLISHER_PASSWORD no .env}"

export NTFY_PASSWORD="$NTFY_PUBLISHER_PASSWORD"
if ntfy user list 2>&1 | grep -q "user $NTFY_PUBLISHER_USER "; then
  ntfy user change-pass "$NTFY_PUBLISHER_USER" >/dev/null
  echo "ntfy: senha do usuario $NTFY_PUBLISHER_USER atualizada"
else
  ntfy user add --role=admin "$NTFY_PUBLISHER_USER" >/dev/null
  echo "ntfy: usuario $NTFY_PUBLISHER_USER criado"
fi
