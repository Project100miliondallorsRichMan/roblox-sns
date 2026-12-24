#!/bin/bash
set -euo pipefail
export AWS_PROFILE=roblox-sns AWS_REGION=ap-northeast-2 AWS_PAGER=""
TAG="${1:?사용법: deploy/create-server.sh <이미지 태그>}"
NAME=roblox-sns-dev
DOMAIN=roblox-sns-dev.duckdns.org
BUDGET=roblox-sns-monthly
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/ssm.sh"

EXISTING=$(aws ec2 describe-instances --filters "Name=tag:Name,Values=$NAME" \
  Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].InstanceId' --output text)
[ -z "$EXISTING" ] || { echo "서버가 이미 있습니다: $EXISTING" >&2; exit 1; }

ACCOUNT=$(aws ecr describe-images --repository-name roblox-sns-backend --image-ids "imageTag=$TAG" \
  --query 'imageDetails[0].registryId' --output text)
IMAGE="$ACCOUNT.dkr.ecr.$AWS_REGION.amazonaws.com/roblox-sns-backend:$TAG"
ACTION=$(aws budgets describe-budget-actions-for-budget --region us-east-1 --account-id "$ACCOUNT" \
  --budget-name "$BUDGET" --query 'Actions[0]' --output json)
ACTION_ID=$(jq -er .ActionId <<< "$ACTION")
FILES=$(COPYFILE_DISABLE=1 tar -C "$HERE" -cz files | base64 | tr -d '\n')

ID=$(aws ec2 run-instances \
  --image-id resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64 \
  --instance-type t4g.small --credit-specification CpuCredits=standard \
  --subnet-id subnet-0b06ac7798c39ef94 --security-group-ids sg-0d3c9cb6e2f7af990 \
  --iam-instance-profile Name=roblox-sns-dev-ec2 --disable-api-termination \
  --metadata-options HttpEndpoint=enabled,HttpTokens=required,HttpPutResponseHopLimit=1 \
  --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeSize=20,VolumeType=gp3,Encrypted=true,DeleteOnTermination=true}' \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME}]" \
  --query 'Instances[0].InstanceId' --output text)
echo "서버 생성: $ID"

DEFINITION=$(jq -c --arg id "$ID" '.Definition | .SsmActionDefinition.InstanceIds = [$id]' <<< "$ACTION")
aws budgets update-budget-action --region us-east-1 --account-id "$ACCOUNT" --budget-name "$BUDGET" \
  --action-id "$ACTION_ID" --definition "$DEFINITION" > /dev/null

for _ in $(seq 60); do
  PING=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$ID" \
    --query 'InstanceInformationList[0].PingStatus' --output text)
  [ "$PING" != Online ] || break
  sleep 5
done
[ "$PING" = Online ] || { echo "SSM 연결 실패" >&2; exit 1; }

run_on_server "$ID" "
dnf install -y -q docker
systemctl enable --now docker
mkdir -p /opt/roblox-sns
echo '$FILES' | base64 -d | tar -xz --no-same-owner --strip-components=1 -C /opt/roblox-sns
chmod 700 /opt/roblox-sns /opt/roblox-sns/*
cp /opt/roblox-sns/*.service /opt/roblox-sns/*.timer /etc/systemd/system/
systemctl daemon-reload
/opt/roblox-sns/deploy.sh '$IMAGE'
systemctl enable --now roblox-sns-backup.timer
systemctl start roblox-sns-duckdns.service
systemctl enable --now roblox-sns-duckdns.timer"

IP=$(aws ec2 describe-instances --instance-ids "$ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
for _ in $(seq 60); do
  RESOLVED=$(dig +short "$DOMAIN" @1.1.1.1 || true)
  [ "$RESOLVED" != "$IP" ] || break
  sleep 5
done
[ "$RESOLVED" = "$IP" ] || { echo "DNS가 ${IP}를 가리키지 않습니다" >&2; exit 1; }

run_on_server "$ID" "docker run -d --name caddy --network app --restart unless-stopped \
  --memory=128m --log-opt max-size=10m --log-opt max-file=3 -p 80:80 -p 443:443 \
  -v /opt/roblox-sns/Caddyfile:/etc/caddy/Caddyfile:ro -v caddy-data:/data caddy:2-alpine"

for _ in $(seq 60); do
  STATUS=$(curl -s -m 10 -o /dev/null -w '%{http_code}' --resolve "$DOMAIN:443:$IP" \
    -X POST "https://$DOMAIN/api/users/sync" || true)
  [ "$STATUS" != 401 ] || break
  sleep 5
done
[ "$STATUS" = 401 ] || { echo "HTTPS 확인 실패: $STATUS" >&2; exit 1; }
echo "완료: https://$DOMAIN"
