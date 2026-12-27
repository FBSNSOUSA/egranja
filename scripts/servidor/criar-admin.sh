#!/bin/sh
# =============================================================
# Granjex - cria o administrador da plataforma (SEU computador)
#   SERVIDOR=granjex@<ip> ADMIN_EMAIL=voce@exemplo.com sh scripts/servidor/criar-admin.sh
# A senha e digitada no terminal do servidor, sem aparecer, e nao fica
# em historico nem em arquivo.
# =============================================================
set -eu
: "${SERVIDOR:?informe SERVIDOR=usuario@ip}"
: "${ADMIN_EMAIL:?informe ADMIN_EMAIL}"
CHAVE=${CHAVE:-$HOME/.ssh/id_ed25519_egranja_vps}
NOME=${ADMIN_NOME:-Administração Granjex}
ssh -t -i "$CHAVE" "$SERVIDOR" "
  stty -echo; printf 'Senha do admin (12+ caracteres): '; read S; stty echo; echo
  stty -echo; printf 'Repita a senha: '; read S2; stty echo; echo
  [ \"\$S\" = \"\$S2\" ] || { echo 'as senhas nao conferem'; exit 1; }
  sudo ADMIN_SENHA=\"\$S\" granjex-compose run --rm -T -e ADMIN_SENHA -e ADMIN_EMAIL='$ADMIN_EMAIL' -e ADMIN_NOME='$NOME' \
    --entrypoint /app/egranja-criar-admin backend
"
