# 개발용 백엔드 AWS 배포

이슈 #6의 개발 서버 문서다. 서버, DB, HTTPS가 모두 동작한다(2026-12-23 확인). 로블록스 쪽 연결은 아직 남아 있다.

## 구성

월 약 3만 원 이내로 쓰기 위해 EC2 1대에서 DB까지 실행한다(사용자 결정, 2026-12-23). RDS는 출시 전에 옮긴다.

```
Roblox 서버 → HTTPS 443 → EC2 [ caddy → backend:8080 → db:5432 ]
```

| 항목 | 내용 |
|---|---|
| 위치 | 서울(`ap-northeast-2`), 기본 VPC |
| 서버 | EC2 `t4g.small` 1대, 암호화된 gp3 20GB, CPU 크레딧 standard, 종료 방지, IMDSv2 필수 |
| 주소 | `https://roblox-sns-dev.duckdns.org`, 탄력적 IP `54.116.110.93` |
| 컨테이너 | Docker 네트워크 `app`에 `db`(`postgres:18-alpine`, 볼륨 `db-data`), `backend`, `caddy`(`caddy:2-alpine`) |
| 이미지 | ECR `roblox-sns-backend:<커밋 12자리>` |
| 인바운드 | 80, 443만 연다. 서버 접속은 Session Manager를 쓴다 |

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

1. `docker build -t <ECR 주소>/roblox-sns-backend:<커밋 12자리> backend`로 이미지를 만들고 ECR에 올린다. 서버가 ARM이므로 ARM용 이미지여야 한다. Apple Silicon Mac에서는 그대로 만들면 된다.
2. Session Manager로 서버에 접속한다.
3. `/opt/roblox-sns/deploy.sh <이미지>`를 실행한다. 스크립트가 비밀값을 읽어 컨테이너를 실행한다.

## 백업

- systemd 타이머 `roblox-sns-backup.timer`가 매일 18:00 UTC(한국 시간 03:00)에 `pg_dump` 결과를 S3 `roblox-sns-dev-backup-693108318194`에 올린다.
- 백업은 7일 뒤 삭제한다. 탈퇴 유저의 데이터도 그때까지 백업에 남는다(`sns_mvp.md` 5절 삭제 정책).
- **서버가 고장 나면 마지막 백업 이후의 데이터는 사라진다.**

## 비용

| `t4g.small` 무료 혜택 | 월 비용(세금 별도) |
|---|---|
| 적용(2027-12-31까지) | 약 $6 |
| 미적용 | 약 $21 |

- 예산은 월 $20이고 50%, 80%, 100%에서 메일이 온다. 무료 혜택이 없으면 예산을 조금 넘는다.
- 100%에서 EC2를 자동으로 중지한다. 요금 집계가 늦어 초과 지출을 완전히 막지는 못한다.
- 예산으로 중지된 서버는 자동으로 켜지지 않는다. EC2를 직접 다시 시작해야 한다.

## 확인 상태

- [x] 백업 1회와 새 DB로의 복원 (2026-12-23)
- [x] 예산 100% 자동 중지 연결 (2026-12-23)
- [x] 외부에서 22, 5432, 8080에 접속할 수 없음 (2026-12-23)
- [x] 외부에서 HTTPS 주소가 응답하고, 비밀키 없는 요청은 401, HTTP는 308로 HTTPS에 연결됨 (2026-12-23)
- [x] EC2를 껐다 켜면 24초 뒤 데이터, 컨테이너 3개, HTTPS, 백업 타이머가 모두 돌아옴 (2026-12-23)
- [ ] Roblox Secrets Store에 `server_secret` 등록
- [ ] `Backend.luau`의 `BASE_URL` 설정

## 출시 전에 할 일

- DB를 RDS PostgreSQL 18로 옮긴다. 단일 AZ `db.t4g.micro`와 gp3 20GB는 월 약 $21가 추가된다([서울 단가](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/ap-northeast-2/index.csv), 2026-12-22 확인).
  - 자동 백업 7일, 스토리지 암호화, 삭제 방지를 켠다. CLI와 API의 백업 보존 기본값은 1일이므로 직접 지정한다.
  - 퍼블릭 액세스를 끄고 백엔드에서 오는 5432만 허용한다. `DB_URL`에 `?sslmode=require`를 붙인다.
- 구매한 도메인으로 바꾼다.
- 무중단 배포가 필요하면 Fargate와 로드밸런서로 옮긴다. RDS를 포함해 월 약 $65부터다.
