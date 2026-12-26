# 개발용 백엔드 AWS 배포

이슈 #6의 개발 서버 문서다. 팀원이 같은 게임과 데이터를 함께 보도록 서버를 계속 켜 둔다(사용자 결정, 2026-12-24). 출시 서버로도 이 서버를 그대로 쓴다(MICcall2004 결정, 2026-12-26). 일상 개발은 로컬 백엔드로 한다. 확인한 범위는 아래 "확인 상태"에 있다.

## 구성

월 약 3만 원 이내로 쓰기 위해 EC2 1대에서 DB까지 실행한다(사용자 결정, 2026-12-23). 초기 출시(1차)도 이 구성에 S3 주기 백업을 보완해 운영하며, RDS는 유저가 늘어난 뒤 옮긴다(사용자 결정, 2026-12-24).

```
Roblox 서버 → HTTPS 443 → EC2 [ caddy → backend:8080 → db:5432 ]
```

| 항목 | 내용 |
|---|---|
| 위치 | 서울(`ap-northeast-2`), 기본 VPC |
| 서버 | EC2 `t4g.small` 1대, 암호화된 gp3 20GB, CPU 크레딧 standard, 종료 방지, IMDSv2 필수 |
| 주소 | `https://roblox-sns-dev.duckdns.org`, 고정 IP는 반납했다. 서버를 켤 때마다, 그리고 5분마다 DuckDNS 기록을 새 IP로 갱신한다 |
| 컨테이너 | Docker 네트워크 `app`에 `db`(`postgres:18-alpine`, 볼륨 `db-data`), `backend`, `caddy`(`caddy:2-alpine`) |
| 이미지 | ECR `roblox-sns-backend:<커밋 12자리>` |
| 인바운드 | 80, 443만 연다. 서버 접속은 Session Manager를 쓴다 |

## 서버 만들기와 지우기

`aws`(프로필 `roblox-sns`), `jq`, `dig`이 필요하다.

```bash
deploy/create-server.sh <이미지 태그>
deploy/delete-server.sh
```

- 만들기: EC2를 만들고 `deploy/files/`를 서버의 `/opt/roblox-sns`에 복사한다. S3에 백업이 있으면 가장 최근 것을 빈 DB에 복원한 뒤 백엔드를 켠다. 마지막에 HTTPS 주소가 401로 응답하는지 확인한다. 예산 자동 중지 대상도 새 서버로 바꾼다.
- 지우기: 백업에 성공해야 진행한다. 지울 서버와 볼륨을 보여 주고, 서버 이름을 입력하면 DuckDNS 기록을 비운 뒤 지운다. 백업한 뒤 지울 때까지 바뀐 데이터는 사라진다.
- 꺼진 서버를 지울 때는 백업하지 못하고 DuckDNS 기록도 비우지 못한다. S3의 최근 백업 시각을 보고 결정한다.
- 이미지, S3 백업, Parameter Store, IAM 역할, 보안 그룹, 예산은 지우지 않는다.
- 만들기가 중간에 실패하면 서버가 남아 요금이 나온다. `delete-server.sh`로 지우고 다시 만든다. DB가 준비되지 않아 백업이 실패하면 EC2를 중지한 뒤 지운다.
- **S3 백업은 7일 뒤 지워진다. 서버를 7일 넘게 지워 두면 데이터가 모두 사라지므로 오래 남길 데이터는 두지 않는다.**
- 서버를 만들 때마다 인증서를 새로 받는다. 같은 주소로 한 주에 5번 넘게 만들면 발급이 막힐 수 있다.

## 환경변수

| 이름 | 값 |
|---|---|
| `DB_URL` | `jdbc:postgresql://db:5432/roblox_sns` |
| `DB_USERNAME` | `roblox_sns`. `deploy.sh`가 설정한다 |
| `DB_PASSWORD` | Parameter Store `/roblox-sns/dev/DB_PASSWORD` |
| `SERVER_SECRET` | Parameter Store `/roblox-sns/dev/SERVER_SECRET`. Roblox Secrets Store에도 `server_secret`으로 같은 값을 넣는다 |
| `ERASURE_WEBHOOK_SECRET` | Parameter Store `/roblox-sns/dev/ERASURE_WEBHOOK_SECRET`. Creator Hub의 데이터 삭제 웹훅에도 같은 값을 넣는다 |

- 하나라도 없으면 백엔드가 시작되지 않는다. 비밀값은 Git과 이미지에 넣지 않는다.
- DB가 같은 호스트의 Docker 네트워크에 있으므로 `DB_URL`에 `sslmode`를 쓰지 않는다.

## 새 버전 배포

서버가 없으면 1번만 하고 `create-server.sh`에 이미지 태그를 넘긴다.

1. `docker build -t <ECR 주소>/roblox-sns-backend:<커밋 12자리> backend`로 이미지를 만들고 ECR에 올린다. 서버가 ARM이므로 ARM용 이미지여야 한다. Apple Silicon Mac에서는 그대로 만들면 된다.
2. Session Manager로 서버에 접속한다.
3. `/opt/roblox-sns/deploy.sh <이미지>`를 실행한다. 스크립트가 비밀값을 읽어 컨테이너를 실행한다.

## 관리자 계정 만들기

관리자 웹은 `https://roblox-sns-dev.duckdns.org/admin-web/index.html`이다. 서버에서 다음을 실행하면 비밀번호를 한 번만 출력한다. Session Manager의 `send-command`로 그대로 실행하면 출력이 AWS 기록에 남으므로, 서버에 직접 접속해 실행하거나 출력을 공개키로 암호화해 받는다.

```bash
docker run --rm --network app --env-file /opt/roblox-sns/backend.env <이미지> --create-admin=<아이디> --spring.main.web-application-type=none
```

## 백업

- systemd 타이머 `roblox-sns-backup.timer`가 6시간마다(00, 06, 12, 18시 UTC) `pg_dump` 결과를 S3 `roblox-sns-dev-backup-693108318194`에 올린다. 서버가 켜져 있을 때만 동작한다.
- 백업은 7일 뒤 삭제한다. 탈퇴 유저의 데이터도 그때까지 백업에 남는다(`sns_mvp.md` 5절 삭제 정책). 복원한 뒤에는 [`ERASURE.md`](ERASURE.md#백업을-복원한-뒤)대로 다시 지운다.
- **서버가 고장 나면 마지막 백업 이후의 데이터는 사라진다.**

### 복구

빈 DB에는 `deploy.sh`가 S3의 최근 백업을 자동으로 복원한다. 다른 시점의 백업을 쓰거나 데이터를 먼저 확인하려면 새 DB에 복원한다. 기존 DB를 덮어쓰지 않는다.

1. 서버에서 백업을 받는다: `aws s3 cp s3://roblox-sns-dev-backup-693108318194/<파일> /tmp/restore.dump`
2. 새 DB를 만든다: `docker exec db createdb -U roblox_sns restored`
3. 복원한다: `docker exec -i db pg_restore -U roblox_sns -d restored --single-transaction --exit-on-error < /tmp/restore.dump`. 중간에 실패하면 아무것도 남지 않는다.
4. 유저 수와 최근 글을 확인한 뒤 백엔드의 `DB_URL`을 새 DB로 바꿔 실행한다.
5. **백업한 뒤 삭제 요청을 받은 유저의 데이터가 되살아난다.** 서비스를 다시 열기 전에 그 유저를 다시 지운다. 방법은 [`ERASURE.md`](ERASURE.md#백업을-복원한-뒤)에 있다.
6. 받은 백업 파일을 지운다.

RDS로 옮긴 뒤에는 자동 백업의 보존 기간을 7일로 하고, 특정 시점 복원으로 새 DB를 만든 다음 4번부터 한다.

## 비용

| 상태 | 비용(세금 별도) |
|---|---|
| 서버가 없을 때 | 월 약 20원 |
| 서버를 한 달 내내 켤 때 | 약 $21. `t4g.small` 무료 혜택([공식 페이지](https://aws.amazon.com/ec2/instance-types/t4/) 기준 2027-12-31까지)을 적용하면 약 $5.5 |

- 서버를 끄기만 하면 디스크 비용이 계속 나온다. 오래 쓰지 않을 때는 지운다.
- 예산은 월 $20이고 50%, 80%, 100%에서 메일이 온다. 서버를 한 달 내내 켜 두면 무료 혜택이 없을 때 예산을 조금 넘는다.
- 100%에서 EC2를 자동으로 중지한다. 요금 집계가 늦어 초과 지출을 완전히 막지는 못한다.
- 예산으로 중지된 서버는 자동으로 켜지지 않는다. EC2를 직접 다시 시작해야 한다.

## 확인 상태

- [x] 백업 1회와 새 DB로의 복원 (2026-12-23)
- [x] 예산 100% 자동 중지 연결 (2026-12-23)
- [x] 외부에서 22, 5432, 8080에 접속할 수 없음 (2026-12-23)
- [x] 외부에서 HTTPS 주소가 응답하고, 비밀키 없는 요청은 401, HTTP는 308로 HTTPS에 연결됨 (2026-12-23)
- [x] 고정 IP를 쓰던 때 EC2를 껐다 켜면 24초 뒤 데이터, 컨테이너 3개, HTTPS, 백업 타이머가 모두 돌아옴 (2026-12-23)
- [x] 재생성 스크립트: EC2 생성 요청의 `--dry-run`, 가짜 `aws`로 두 스크립트의 순서와 실패 시 중단, 로컬 PostgreSQL 18에서 복원 부분 (2026-12-23)
- [x] 로컬 PostgreSQL 18에서 게시물과 팔로우가 든 DB를 백업해 새 DB에 복원하고, 백엔드가 그 DB로 프로필을 조회함 (2026-12-23)
- [x] 재생성 스크립트를 실제 AWS에서 끝까지 실행하고, 옛 백업 복원과 V9 적용, 비밀키를 넣은 호출의 응답을 확인 (2026-12-24)
- [x] 비공개 테스트 게임의 Roblox Secrets Store에 `server_secret`을 등록하고(도메인은 `roblox-sns-dev.duckdns.org`로 제한) 실제 Roblox에서 접속해 유저, 글, 좋아요, 댓글이 AWS DB에 저장됨 (2026-12-24). 이 게임(`Miccall_04` 소유)을 그대로 출시용으로 쓴다(MICcall2004 결정, 2026-12-26)
- [x] 백엔드 주소 선택(`BackendTarget.luau`, #100). Studio는 로컬 비밀키가 있으면 localhost, 없으면 예시 응답을 쓰고, 실제 게임은 AWS를 쓴다
- [x] `main` `12552bd9160b`(Flyway V10) 배포 및 `/roblox-sns/dev/ERASURE_WEBHOOK_SECRET` 등록, 새 `deploy.sh`·`Caddyfile`(1MB 제한)·6시간 백업 타이머·컨테이너 메모리 상한(`db` 512MB, `backend` 1024MB/`-Xmx768m`, `caddy` 128MB) 적용, HTTPS 응답(`/api/users/sync` 401, `/webhooks/roblox/erasure` 401, `/admin-web/index.html` 200) 확인 (2026-12-24)
- [x] 백업한 뒤 `main` `0d8d93a2d117` 배포. Flyway는 V10 그대로이고 HTTPS 응답(`/api/users/sync` 401, `/api/notifications/unread` 401) 확인 (2026-12-26)
- [x] 백업한 뒤 `main` `5408274a5da9` 배포, Flyway V11 적용 성공 (2026-12-26)
- [x] `backend` 컨테이너를 끈 채 실제 게임(PC)에 접속하면 오류 안내와 "다시 시도"가 나오고, 켠 뒤 누르면 데이터를 다시 불러옴 (#194, 2026-12-26). 플레이 도중에 꺼지는 경우는 확인하지 않았다

## 출시 전에 할 일

- 1차 출시는 현재 EC2 1대 + Docker PostgreSQL + S3 백업 구성으로 시작한다. 6시간 백업 주기, 컨테이너별 메모리 상한(`db` 512MB, `backend` 1024MB/`-Xmx768m`, `caddy` 128MB), Docker 로그 로테이션(`10m` x 3)은 적용했다.

## 유저 증가 후 검토할 일

- DAU가 늘어 몇 시간 치 데이터 유실도 감수하기 어렵거나, 2차 출시 이후 포인트·유료 요소가 붙거나, 백엔드 확장이 필요할 때 DB를 RDS PostgreSQL 18로 옮긴다. 단일 AZ `db.t4g.micro`와 gp3 20GB는 월 약 $21가 추가된다([서울 단가](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/ap-northeast-2/index.csv), 2026-12-22 확인).
  - 자동 백업 7일, 스토리지 암호화, 삭제 방지를 켠다. CLI와 API의 백업 보존 기본값은 1일이므로 직접 지정한다.
  - 퍼블릭 액세스를 끄고 백엔드에서 오는 5432만 허용한다. `DB_URL`에 `?sslmode=require`를 붙인다.
- 무중단 배포가 필요하면 Fargate와 로드밸런서로 옮긴다. RDS를 포함해 월 약 $65부터다.
