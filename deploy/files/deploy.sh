#!/bin/bash
set -euo pipefail
umask 077
IMAGE="$1"
REGION=ap-northeast-2
DIR=/opt/roblox-sns
LOGS="--log-opt max-size=10m --log-opt max-file=3"
secret() { aws ssm get-parameter --region $REGION --with-decryption --name "/roblox-sns/dev/$1" --query Parameter.Value --output text; }
DB_PASSWORD=$(secret DB_PASSWORD)
SERVER_SECRET=$(secret SERVER_SECRET)
ERASURE_WEBHOOK_SECRET=$(secret ERASURE_WEBHOOK_SECRET)
printf 'POSTGRES_DB=roblox_sns\nPOSTGRES_USER=roblox_sns\nPOSTGRES_PASSWORD=%s\n' "$DB_PASSWORD" > $DIR/db.env
printf 'DB_URL=jdbc:postgresql://db:5432/roblox_sns\nDB_USERNAME=roblox_sns\nDB_PASSWORD=%s\nSERVER_SECRET=%s\nERASURE_WEBHOOK_SECRET=%s\n' "$DB_PASSWORD" "$SERVER_SECRET" "$ERASURE_WEBHOOK_SECRET" > $DIR/backend.env
aws ecr get-login-password --region $REGION | docker login -u AWS --password-stdin "${IMAGE%%/*}" >/dev/null 2>&1
docker pull -q "$IMAGE"
docker logout "${IMAGE%%/*}" >/dev/null
docker network inspect app >/dev/null 2>&1 || docker network create app
docker inspect db >/dev/null 2>&1 || docker run -d --name db --network app --restart unless-stopped --memory=512m $LOGS --env-file $DIR/db.env -v db-data:/var/lib/postgresql postgres:18-alpine
until docker exec db pg_isready -h 127.0.0.1 -U roblox_sns -d roblox_sns >/dev/null; do sleep 1; done
EMPTY=$(docker exec db psql -U roblox_sns -d roblox_sns -Atc "SELECT to_regclass('public.flyway_schema_history') IS NULL")
if [ "$EMPTY" = t ]; then
  BUCKET=roblox-sns-dev-backup-693108318194
  KEY=$(aws s3api list-objects-v2 --region $REGION --bucket $BUCKET --query 'Contents[-1].Key' --output text)
  if [ "$KEY" != None ]; then
    aws s3 cp --region $REGION --only-show-errors "s3://$BUCKET/$KEY" $DIR/restore.dump
    docker exec -i db pg_restore -U roblox_sns -d roblox_sns --single-transaction --exit-on-error < $DIR/restore.dump
    rm $DIR/restore.dump
    echo "복원: $KEY"
  fi
fi
docker rm -f backend >/dev/null 2>&1 || true
docker run -d --name backend --network app --restart unless-stopped --memory=1024m -e JAVA_TOOL_OPTIONS=-Xmx768m $LOGS --env-file $DIR/backend.env "$IMAGE"
