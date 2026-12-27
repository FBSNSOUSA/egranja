#!/bin/sh
# =============================================================
# Granjex - prepara o servidor (roda no SEU computador)
#   SERVIDOR=granjex@<ip> sh scripts/servidor/preparar.sh
# =============================================================
set -eu
: "${SERVIDOR:?informe SERVIDOR=usuario@ip}"
CHAVE=${CHAVE:-$HOME/.ssh/id_ed25519_egranja_vps}
DIR=$(cd "$(dirname "$0")" && pwd)
SSH="ssh -i $CHAVE -o StrictHostKeyChecking=accept-new"

scp -i "$CHAVE" -o StrictHostKeyChecking=accept-new "$DIR/instalar.sh" "$SERVIDOR:/tmp/granjex-instalar.sh"
$SSH "$SERVIDOR" 'sudo sh /tmp/granjex-instalar.sh && rm -f /tmp/granjex-instalar.sh'
echo "Proximo passo: sh scripts/servidor/gerar-env.sh  (e depois o deploy.sh)"
