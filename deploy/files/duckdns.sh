#!/bin/bash
set -euo pipefail
TOKEN=$(aws ssm get-parameter --region ap-northeast-2 --with-decryption --name /roblox-sns/dev/DUCKDNS_TOKEN --query Parameter.Value --output text)
IMDS=$(curl -sf -m 5 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
IP=$(curl -sf -m 5 -H "X-aws-ec2-metadata-token: $IMDS" http://169.254.169.254/latest/meta-data/public-ipv4)
RESULT=$(printf 'url = "https://www.duckdns.org/update?domains=roblox-sns-dev&token=%s&ip=%s"\n' "$TOKEN" "$IP" | curl -sf -m 20 -K -)
echo "$IP $RESULT"
[ "$RESULT" = OK ]
