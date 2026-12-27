#!/bin/sh
# =============================================================
# Granjex - backup diario (roda NO SERVIDOR pelo cron, 03:30)
# Banco (pg_dump) + fotos (volume do MinIO) em /opt/granjex/backups,
# 14 dias de retencao. Se RCLONE_DESTINO estiver no .env (ex.:
# "drive:granjex-backups"), copia tambem para fora do servidor.
# Restauracao: docs/DEPLOY.md, secao "Restaurar um backup".
# =============================================================
set -eu
B=/opt/granjex
DIR=$B/backups
DATA=$(date +%Y%m%d-%H%M)
# le so o necessario do .env (ele tem valores com espacos e <>)
v() { sed -n "s/^$1=//p" $B/.env | tail -1; }
PGUSER=$(v POSTGRES_USER)
PGDB=$(v POSTGRES_DB)
DESTINO=$(v RCLONE_DESTINO)

granjex-compose exec -T postgres pg_dump -U "$PGUSER" -d "$PGDB" --no-owner --format=custom \
  > "$DIR/banco-$DATA.dump"
docker run --rm -v egranja_minio_data:/dados:ro -v "$DIR":/saida alpine:3.20 \
  tar -czf "/saida/midia-$DATA.tar.gz" -C /dados .

find "$DIR" -type f -mtime +14 -delete

if [ -n "$DESTINO" ]; then
  rclone copy "$DIR" "$DESTINO" --max-age 2d
  rclone delete "$DESTINO" --min-age 30d || true
fi
echo "$(date '+%F %T') backup ok: banco-$DATA.dump midia-$DATA.tar.gz"
