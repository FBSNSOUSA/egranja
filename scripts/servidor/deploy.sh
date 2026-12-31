#!/bin/sh
# =============================================================
# Granjex - publica a versao atual (HEAD) no servidor (SEU computador)
#   SERVIDOR=granjex@<ip> sh scripts/servidor/deploy.sh
# Envia o codigo do commit atual (nao precisa de acesso ao GitHub no
# servidor), o .env de producao, e sobe com o compose de producao.
# Mudancas nao commitadas NAO vao. Guarda as 3 ultimas versoes.
# =============================================================
set -eu
: "${SERVIDOR:?informe SERVIDOR=usuario@ip}"
CHAVE=${CHAVE:-$HOME/.ssh/id_ed25519_egranja_vps}
ENVFILE=${ENVFILE:-$HOME/.granjex/producao.env}
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
SSH="ssh -i $CHAVE -o StrictHostKeyChecking=accept-new"
SCP="scp -i $CHAVE -o StrictHostKeyChecking=accept-new"

[ -f "$ENVFILE" ] || { echo "falta $ENVFILE (rode gerar-env.sh)" >&2; exit 1; }
cd "$RAIZ"
[ -z "$(git status --porcelain --untracked-files=no)" ] || echo "AVISO: ha mudancas nao commitadas; vai so o que esta commitado"
VERSAO=$(git rev-parse --short HEAD)
PACOTE="${TMPDIR:-/tmp}/granjex-$VERSAO.tar.gz"

echo "==> empacotando $VERSAO"
git archive --format=tar.gz -o "$PACOTE" HEAD
$SCP "$PACOTE" "$SERVIDOR:/tmp/granjex.tar.gz"
$SCP "$ENVFILE" "$SERVIDOR:/tmp/granjex.env"
rm -f "$PACOTE"

echo "==> subindo no servidor (o primeiro build leva de 10 a 20 minutos)"
$SSH "$SERVIDOR" "sudo VERSAO=$VERSAO sh -s" <<'REMOTO'
set -eu
B=/opt/granjex
D=$B/releases/$VERSAO
rm -rf "$D" && mkdir -p "$D"
tar -xzf /tmp/granjex.tar.gz -C "$D" && rm -f /tmp/granjex.tar.gz
install -m 0600 /tmp/granjex.env $B/.env && rm -f /tmp/granjex.env
ln -sfn "$D" $B/atual
install -m 0750 "$D/scripts/servidor/backup.sh" $B/bin/backup.sh
cat > /usr/local/bin/granjex-compose <<'W'
#!/bin/sh
cd /opt/granjex/atual && exec docker compose --env-file /opt/granjex/.env -f docker/docker-compose.yml -f docker/docker-compose.prod.yml "$@"
W
chmod 0755 /usr/local/bin/granjex-compose
granjex-compose up -d --build --remove-orphans --wait --wait-timeout 600
# site, caddy e mosquitto montam arquivos de $B/atual; o Docker resolve o link
# na criacao do container, entao sem recriar eles continuariam apontando para
# a versao antiga (e quebram quando ela e apagada abaixo).
granjex-compose up -d --force-recreate --no-deps --wait --wait-timeout 300 site caddy mosquitto
docker image prune -f >/dev/null
# guarda as 3 ultimas versoes
ls -1dt $B/releases/* | tail -n +4 | xargs -r rm -rf
granjex-compose ps --format 'table {{.Service}}\t{{.Status}}'
REMOTO

DOM=$(sed -n 's/^DOMINIO=//p' "$ENVFILE")
echo
echo "Publicado $VERSAO:  https://app.$DOM   (site: https://$DOM)"
