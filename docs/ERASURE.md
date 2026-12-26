# 데이터 삭제 요청 처리

로블록스가 유저의 데이터 삭제를 요청하면 백엔드의 웹훅이 자동으로 지운다. 형식과 삭제 범위는 [`api.md`](api.md#데이터-삭제-웹훅)에 있다. 이 문서는 웹훅 등록과, 자동 삭제가 빠졌을 때 사람이 하는 일을 다룬다.

## 웹훅 등록 (게임 소유 계정마다 한 번)

그룹 게임은 그룹 소유자만 등록하고 받을 수 있다.

1. 비밀키를 만들어 Parameter Store의 `/roblox-sns/dev/ERASURE_WEBHOOK_SECRET`에 `SecureString`으로 저장한다. 값은 Git, 이슈, 채팅에 남기지 않는다. 그다음 **켜져 있는 서버의 `/opt/roblox-sns/deploy.sh`를 새 파일로 바꾼 뒤** 배포한다. 옛 파일로 배포하면 비밀키가 전달되지 않아 백엔드가 시작되지 않는다. `Caddyfile`도 새 파일로 바꾸고 `caddy` 컨테이너를 다시 시작해야 요청 크기 제한이 적용된다.
2. 게임을 소유한 계정으로 로그인해 계정 설정의 [Webhook 화면](https://create.roblox.com/settings/webhooks)을 연다. 게임의 Configurations에 있는 Webhook에는 삭제 트리거가 없다.
3. Webhook URL은 `https://roblox-sns-dev.duckdns.org/webhooks/roblox/erasure`, 이름은 `roblox-sns-erasure`로 넣는다. "보안 비밀 포함"을 켜고 1번과 같은 비밀키를 넣는다.
4. 트리거는 "규정 준수" 아래의 "삭제권 이행 요청"(`Right to Erasure Request`)을 고른다.
5. "샘플 응답 전송"을 눌러 서버가 `200`을 보내는지 확인하고 "저장"을 누른다. 테스트로는 아무 데이터도 지워지지 않는다.

비공개 테스트 게임을 소유한 MICcall2004의 계정(`Miccall_04`)에는 등록했고, 샘플 응답에 서버가 `200`을 보냈다(2026-12-26). 출시용 게임을 소유한 계정이 다르면 그 계정에서 다시 등록한다.

비밀키를 바꿀 때는 Parameter Store와 Creator Hub를 모두 바꾸고 다시 배포한다.

## 매일 확인

로블록스는 처리할 삭제 요청이 있는 게임의 제작자에게 매일 받은 메시지함으로 목록을 보낸다. 웹훅을 등록해도 온다. 확인 담당은 minstouch다(MICcall2004 결정, 2026-12-25).

메시지는 게임 소유자의 메시지함으로 온다. 소유자가 minstouch가 아니면 소유자가 메시지를 minstouch에게 전달해야 한다.

1. 메시지에 있는 유저 ID마다 서버에서 데이터가 남았는지 확인한다. 결과가 `0`이면 끝이다.

   ```bash
   sudo docker exec db psql -U roblox_sns -d roblox_sns -Atc "SELECT count(*) FROM users WHERE roblox_user_id = <유저 ID>"
   ```

2. `1`이면 아래 "직접 지우기"를 한다. 요청 뒤에 다시 가입한 유저도 `1`이다. 구분할 수 없으면 지운다.
3. 빠진 요청이 있었다면 Creator Hub에서 웹훅을 확인한다. 로블록스는 5번 실패하면 웹훅 보내기를 멈추므로, 원인을 고친 뒤 웹훅을 다시 저장한다.

서버를 지우거나 꺼 둔 동안 온 웹훅은 모두 실패한다. 서버를 다시 켜거나 만들면 웹훅을 다시 저장하고, 서버가 없던 동안의 요청 메시지를 처리한다.

## 직접 지우기

지운 데이터는 되돌릴 수 없다. 유저 ID를 다시 확인하고, Session Manager로 서버에 접속해 실행한다. SQL로 직접 지우지 않는다. 신고가 남고 다른 글의 좋아요 수와 댓글 수가 어긋난다.

```bash
USER_ID=<유저 ID>
SECRET=$(sudo aws ssm get-parameter --region ap-northeast-2 --with-decryption \
  --name /roblox-sns/dev/ERASURE_WEBHOOK_SECRET --query Parameter.Value --output text)
BODY="{\"EventType\":\"RightToErasureRequest\",\"EventPayload\":{\"UserId\":$USER_ID}}"
TIME=$(date +%s)
SIGNATURE=$(printf '%s.%s' "$TIME" "$BODY" | openssl dgst -sha256 -hmac "$SECRET" -binary | base64)
curl -i https://roblox-sns-dev.duckdns.org/webhooks/roblox/erasure \
  -H 'Content-Type: application/json' -H "roblox-signature: t=$TIME,v1=$SIGNATURE" -d "$BODY"
unset SECRET
```

`200`이 나오면 "매일 확인"의 1번으로 다시 확인한다.

## 백업을 복원한 뒤

백업에는 그 뒤에 지운 유저가 남아 있다. 새 서버를 만들 때도 최근 백업이 자동으로 복원된다. 복원하면 백업 시각 이후에 온 삭제 요청 메시지를 모두 찾아, 각 유저를 다시 확인하고 지운다.
