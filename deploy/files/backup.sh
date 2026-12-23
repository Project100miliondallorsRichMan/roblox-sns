#!/bin/bash
set -euo pipefail
umask 077
BUCKET=roblox-sns-dev-backup-693108318194
FILE=$(mktemp)
trap 'rm -f "$FILE"' EXIT
docker exec db psql -U roblox_sns -d roblox_sns -Atc "SELECT 'public.flyway_schema_history'::regclass" > /dev/null
docker exec db pg_dump -U roblox_sns -Fc roblox_sns > "$FILE"
test -s "$FILE"
aws s3 cp --region ap-northeast-2 --only-show-errors "$FILE" "s3://$BUCKET/roblox_sns-$(date -u +%Y%m%dT%H%M%SZ).dump"
