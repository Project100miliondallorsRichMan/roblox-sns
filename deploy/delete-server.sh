#!/bin/bash
set -euo pipefail
export AWS_PROFILE=roblox-sns AWS_REGION=ap-northeast-2 AWS_PAGER=""
NAME=roblox-sns-dev
source "$(dirname "$0")/ssm.sh"

SERVER=$(aws ec2 describe-instances --filters "Name=tag:Name,Values=$NAME" \
  Name=instance-state-name,Values=running,stopped \
  --query 'Reservations[].Instances[].[InstanceId,State.Name]' --output text)
[ "$(wc -w <<< "$SERVER")" -eq 2 ] || { echo "켜져 있거나 꺼진 서버가 정확히 1대여야 합니다: $SERVER" >&2; exit 1; }
read -r ID STATE <<< "$SERVER"

if [ "$STATE" = running ]; then
  run_on_server "$ID" /opt/roblox-sns/backup.sh
  echo "백업 완료"
else
  echo "서버가 꺼져 있어 백업할 수 없고 DuckDNS 기록도 남습니다. S3의 최근 백업:"
  aws s3api list-objects-v2 --bucket roblox-sns-dev-backup-693108318194 \
    --query 'Contents[-1].[Key,LastModified]' --output text
fi

VOLUMES=$(aws ec2 describe-volumes --filters "Name=attachment.instance-id,Values=$ID" \
  --query 'Volumes[].VolumeId' --output text)
KEPT_VOLUMES=$(aws ec2 describe-volumes --filters "Name=attachment.instance-id,Values=$ID" \
  Name=attachment.delete-on-termination,Values=false --query 'Volumes[].VolumeId' --output text)
echo "지울 서버: $ID"
echo "지울 볼륨: $VOLUMES"
read -r -p "지우려면 서버 이름($NAME)을 입력하세요: " ANSWER
[ "$ANSWER" = "$NAME" ] || { echo "취소했습니다" >&2; exit 1; }

if [ "$STATE" = running ]; then
  run_on_server "$ID" '
systemctl disable --now roblox-sns-duckdns.timer
systemctl stop roblox-sns-duckdns.service
TOKEN=$(aws ssm get-parameter --region ap-northeast-2 --with-decryption --name /roblox-sns/dev/DUCKDNS_TOKEN --query Parameter.Value --output text)
RESULT=$(printf '\''url = "https://www.duckdns.org/update?domains=roblox-sns-dev&token=%s&clear=true"\n'\'' "$TOKEN" | curl -sf -m 20 -K -)
[ "$RESULT" = OK ]'
fi

aws ec2 modify-instance-attribute --instance-id "$ID" --no-disable-api-termination
aws ec2 terminate-instances --instance-ids "$ID" > /dev/null
aws ec2 wait instance-terminated --instance-ids "$ID"
for VOLUME in $KEPT_VOLUMES; do
  aws ec2 wait volume-available --volume-ids "$VOLUME"
  aws ec2 delete-volume --volume-id "$VOLUME"
done
echo "삭제 완료: $ID $VOLUMES"
