# 개발용 백엔드 AWS 배포

이슈 #6의 개발 서버 문서다. 평소에는 서버를 지워 두고, 실제 게임이나 휴대폰에서 확인할 때만 만든다(사용자 결정, 2026-12-23). 일상 개발은 로컬 백엔드로 한다.

**재생성 스크립트는 아직 실제로 끝까지 실행해 보지 않았다.** 확인한 범위는 아래 "확인 상태"에 있다.

## 구성

월 약 3만 원 이내로 쓰기 위해 EC2 1대에서 DB까지 실행한다(사용자 결정, 2026-12-23). RDS는 출시 전에 옮긴다.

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

- 하나라도 없으면 백엔드가 시작되지 않는다. 비밀값은 Git과 이미지에 넣지 않는다.
- DB가 같은 호스트의 Docker 네트워크에 있으므로 `DB_URL`에 `sslmode`를 쓰지 않는다.

## 새 버전 배포

서버가 없으면 1번만 하고 `create-server.sh`에 이미지 태그를 넘긴다.

1. `docker build -t <ECR 주소>/roblox-sns-backend:<커밋 12자리> backend`로 이미지를 만들고 ECR에 올린다. 서버가 ARM이므로 ARM용 이미지여야 한다. Apple Silicon Mac에서는 그대로 만들면 된다.
2. Session Manager로 서버에 접속한다.
3. `/opt/roblox-sns/deploy.sh <이미지>`를 실행한다. 스크립트가 비밀값을 읽어 컨테이너를 실행한다.

## 백업

- systemd 타이머 `roblox-sns-backup.timer`가 매일 18:00 UTC(한국 시간 03:00)에 `pg_dump` 결과를 S3 `roblox-sns-dev-backup-693108318194`에 올린다. 서버가 켜져 있을 때만 동작한다.
- 백업은 7일 뒤 삭제한다. 탈퇴 유저의 데이터도 그때까지 백업에 남는다(`sns_mvp.md` 5절 삭제 정책).
- **서버가 고장 나면 마지막 백업 이후의 데이터는 사라진다.**

## 비용

| 상태 | 비용(세금 별도) |
|---|---|
| 서버가 없을 때 | 월 약 20원 |
| 서버를 켜 둔 동안 | 시간당 약 $0.03. `t4g.small` 무료 혜택(2027-12-31까지)을 적용하면 약 $0.01 |

- 서버를 끄기만 하면 디스크 비용이 계속 나온다. 다 쓰면 지운다.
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
- [ ] 재생성 스크립트를 실제 AWS에서 끝까지 실행
- [ ] Roblox Secrets Store에 `server_secret` 등록. 게임 소유 계정이 정해지지 않아 남아 있다
- [ ] 백엔드 주소 선택(`BackendTarget.luau`, `feat/backend-target`에서 작업 중). Studio는 로컬 비밀키가 있으면 localhost, 없으면 예시 응답을 쓰고, 실제 게임은 AWS를 쓴다

## 출시 전에 할 일

- DB를 RDS PostgreSQL 18로 옮긴다. 단일 AZ `db.t4g.micro`와 gp3 20GB는 월 약 $21가 추가된다([서울 단가](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/ap-northeast-2/index.csv), 2026-12-22 확인).
  - 자동 백업 7일, 스토리지 암호화, 삭제 방지를 켠다. CLI와 API의 백업 보존 기본값은 1일이므로 직접 지정한다.
  - 퍼블릭 액세스를 끄고 백엔드에서 오는 5432만 허용한다. `DB_URL`에 `?sslmode=require`를 붙인다.
- 구매한 도메인으로 바꾼다.
- 무중단 배포가 필요하면 Fargate와 로드밸런서로 옮긴다. RDS를 포함해 월 약 $65부터다.
