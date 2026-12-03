#!/bin/sh
# =============================================================
# eGranja - prepara o MinIO  [SEC-008, D41]
# - cria o bucket da aplicacao (privado);
# - cria o usuario da aplicacao (STORAGE_ACCESS_KEY) com policy restrita
#   ao bucket, separado do root (MINIO_ROOT_USER), que fica so para admin.
# Idempotente: pode rodar a cada subida.
# =============================================================
set -eu
: "${MINIO_ROOT_USER:?}"
: "${MINIO_ROOT_PASSWORD:?}"
: "${STORAGE_BUCKET:?}"
: "${STORAGE_ACCESS_KEY:?}"
: "${STORAGE_SECRET_KEY:?}"
ENDPOINT="${MINIO_ENDPOINT:-http://minio:9000}"

mc alias set local "$ENDPOINT" "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" >/dev/null
mc mb --ignore-existing "local/$STORAGE_BUCKET"
mc anonymous set none "local/$STORAGE_BUCKET" >/dev/null

POLICY=/tmp/egranja-app-policy.json
cat > "$POLICY" <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {"Effect": "Allow",
     "Action": ["s3:GetBucketLocation", "s3:ListBucket"],
     "Resource": ["arn:aws:s3:::${STORAGE_BUCKET}"]},
    {"Effect": "Allow",
     "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject",
                "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"],
     "Resource": ["arn:aws:s3:::${STORAGE_BUCKET}/*"]}
  ]
}
EOF

mc admin policy create local egranja-app "$POLICY" >/dev/null
mc admin user add local "$STORAGE_ACCESS_KEY" "$STORAGE_SECRET_KEY" >/dev/null
mc admin policy attach local egranja-app --user "$STORAGE_ACCESS_KEY" >/dev/null 2>&1 || true
echo "minio: bucket '$STORAGE_BUCKET' e usuario '$STORAGE_ACCESS_KEY' prontos"
