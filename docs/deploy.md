# 개발용 백엔드 AWS 배포 계획

이슈 #6의 준비 문서다. 아직 AWS에 만든 것은 없다.

## 결정 사항

| 항목 | 상태 | 내용 |
|---|---|---|
| 구성 | 확정 | A안: EC2 `t4g.small` 1대 + RDS PostgreSQL 18. 예상 비용은 월 약 $42 |
| 리전 | 확정 | 서울(`ap-northeast-2`). Roblox 게임 서버와의 지연 시간은 미확인 |
| 알림 예산 | 확정 | 월 $50 |
| 백업 보존 기간 | 확정 | 7일. 탈퇴 유저의 데이터도 백업에 최대 7일 남는다(`sns_mvp.md` 5절 삭제 정책) |
| 도메인 | 확정 | 개발용은 DuckDNS 무료 주소(`<이름>.duckdns.org`)를 쓴다. 출시 전에 구매한 도메인으로 바꾼다 |

## 구성안 비교

서울 리전, 매월 730시간, 온디맨드, 세금과 무료 혜택 제외 기준이다.

| | A. EC2 1대 (확정) | B. Fargate + 로드밸런서 | C. B + 프라이빗 서브넷 |
|---|---|---|---|
| 구성 | EC2 `t4g.small` 호스트에 Caddy 설치, 백엔드는 컨테이너로 실행 | ECS Fargate(ARM) 0.5 vCPU/1GB 1개, ALB | B의 컨테이너를 프라이빗 서브넷에 두고 NAT Gateway 1개 사용 |
| 월 비용 | **약 $42** | **약 $65** + LCU | **약 $109** + LCU, NAT 처리량 |
| 장점 | 가장 싸고 구조가 단순함 | 서버 관리가 없고 무중단 교체 가능 | 컨테이너에 공인 IP가 없음 |
| 단점 | 서버 1대가 멈추면 API도 멈춤. OS 패치를 직접 함 | 로드밸런서와 공인 IP 비용이 큼 | NAT Gateway만 월 $43 |

모든 안에서 DB는 RDS PostgreSQL 18, `db.t4g.micro`, 단일 AZ, gp3 20GB다.

**A로 확정했다.** 개발용이라 짧은 중단을 감수할 수 있고 비용이 가장 낮다. 같은 이미지를 쓰므로 출시 전에 B로 옮길 수 있다.

App Runner는 2026-04-30부터 신규 고객을 받지 않아 제외했다([공지](https://docs.aws.amazon.com/apprunner/latest/relnotes/relnotes.html)).

### 계산 근거

| 항목 | 단가 | 월 비용 | A | B | C |
|---|---|---|---|---|---|
| RDS `db.t4g.micro` | $0.025/시간 | 18.25 | O | O | O |
| RDS gp3 20GB | $0.131/GB | 2.62 | O | O | O |
| Route 53 호스팅 영역 | $0.50/개 | 0.50 | O | O | O |
| ECR 이미지 1GB | $0.10/GB | 0.10 | O | O | O |
| EC2 `t4g.small` | $0.0208/시간 | 15.18 | O | | |
| EBS gp3 20GB | $0.0912/GB | 1.82 | O | | |
| Fargate ARM 0.5 vCPU + 1GB | $0.03725/vCPU시간, $0.00409/GB시간 | 16.58 | | O | O |
| ALB | $0.0225/시간 | 16.43 | | O | O |
| NAT Gateway | $0.059/시간 | 43.07 | | | O |
| 공인 IPv4 | $0.005/시간, 개당 3.65 | | 1개 | 3개 (ALB 2, 컨테이너 1) | 3개 (ALB 2, NAT 1) |
| **합계** | | | **42.13** | **65.43** | **108.50** |

버지니아 A안(약 $32): [RDS](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/us-east-1/index.csv) $0.016/시간과 gp3 $0.115/GB, [EC2](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/current/us-east-1/index.csv) $0.0168/시간과 EBS $0.08/GB, [공인 IPv4](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/current/us-east-1/index.csv) $0.005/시간, [ECR](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonECR/current/us-east-1/index.csv) $0.10/GB, Route 53 $0.50.

쓰는 만큼 더 나오는 비용:
- 인터넷으로 나가는 데이터: 월 100GB까지 무료, 이후 $0.126/GB
- 다른 AZ 사이 전송: 방향마다 $0.01/GB. EC2와 RDS를 같은 AZ에 두면 피할 수 있다
- ALB LCU: $0.008/시간. 1 LCU를 계속 쓰면 월 $5.84
- NAT 처리량: $0.059/GB
- RDS 백업: 리전의 DB 스토리지 총량(여기서는 20GB)까지 무료, 이후 $0.095/GB-월
- CPU를 기준치 이상 계속 쓸 때: EC2 $0.04, RDS $0.075 (vCPU시간당)
- CloudWatch Logs를 쓸 때: 수집 $0.76/GB

### 무료 혜택 (계정마다 다름)

- `t4g.small`은 2027-12-31까지 모든 계정에 매월 750시간 무료다. 서울도 포함된다. 적용되면 A안은 약 $27이다([FAQ](https://aws.amazon.com/ec2/faqs/)).
- 신규 계정은 크레딧 $100를 받고, 활동을 완료하면 최대 $100를 더 받는다([설명](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier-plans.html)).
- **주의:** Free 플랜은 6개월이 지나거나 크레딧을 다 쓰면 계정이 자동으로 닫힌다. 계속 쓰려면 Paid 플랜으로 바꾼다.

### 출처 (2026-12-22 확인)

단가는 AWS 공개 가격 파일의 서울 리전 값이다(버지니아 링크는 위 계산 근거에 있다): [EC2, EBS, NAT](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/current/ap-northeast-2/index.csv)(200MB), [RDS](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRDS/current/ap-northeast-2/index.csv), [Fargate](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonECS/current/ap-northeast-2/index.csv), [ALB](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSELB/current/ap-northeast-2/index.csv), [공인 IPv4](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/current/ap-northeast-2/index.csv), [ECR](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonECR/current/ap-northeast-2/index.csv), [데이터 전송](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSDataTransfer/current/ap-northeast-2/index.csv), [CloudWatch](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCloudWatch/current/ap-northeast-2/index.csv), [Route 53](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonRoute53/current/index.csv).
읽기 쉬운 가격 페이지: [EC2](https://aws.amazon.com/ec2/pricing/on-demand/), [RDS](https://aws.amazon.com/rds/postgresql/pricing/), [VPC](https://aws.amazon.com/vpc/pricing/).

## 네트워크 (A안)

```
Roblox 서버 → HTTPS 443 → EC2 (Caddy → 백엔드 8080) → 5432 → RDS
```

- EC2 보안 그룹: 인바운드 80, 443만 연다. 80은 인증서 발급과 HTTPS 전환용이다. 8080과 22는 열지 않는다.
- 서버 접속은 SSH 대신 Systems Manager Session Manager를 쓴다.
- RDS: 퍼블릭 액세스를 끄고, 인터넷 경로가 없는 서브넷에 둔다. 서브넷 그룹에는 AZ가 2개 이상 필요하다.
- RDS 보안 그룹: EC2 보안 그룹에서 오는 5432만 허용한다.

## 환경변수

| 이름 | 값 |
|---|---|
| `DB_URL` | `jdbc:postgresql://<RDS 엔드포인트>:5432/<DB 이름>?sslmode=require` |
| `DB_USERNAME` | DB 유저 이름 |
| `DB_PASSWORD` | DB 비밀번호 |
| `SERVER_SECRET` | `X-Server-Secret` 헤더와 비교할 값. Roblox Secrets Store에도 같은 값을 넣는다 |

원본은 Parameter Store의 SecureString(standard, 추가 요금 없음)에 둔다. Git과 이미지에는 넣지 않는다.

## 배포 순서 (A안)

코드 준비는 끝났다. 이슈 #3(DB 연결)과 #4(`X-Server-Secret` 검증)가 머지되어 있다. 환경변수 4개 중 하나라도 없으면 백엔드가 시작되지 않는다.

1. **비용 알림:** AWS Budgets에 월 $50 예산을 만들고 50%, 80%, 100%에서 이메일을 받는다. 알림은 무료지만 지출을 막아 주지는 않는다.
2. **네트워크:** VPC, 서브넷, 보안 그룹을 위 구성대로 만든다.
3. **RDS:** PostgreSQL 18(테스트, 로컬과 같은 버전)로 만들고 자동 백업 보존 기간 7일, 스토리지 암호화, 삭제 방지를 설정한다. API나 CLI로 만들면 보존 기간 기본값이 1일이므로 직접 지정한다.
4. **비밀값:** Parameter Store에 환경변수 값을 저장한다.
5. **이미지:** `docker build -t <ECR 주소>:<커밋> backend`로 만들어 ECR에 올린다. Apple Silicon Mac에서 만든 이미지는 ARM용이라 `t4g`에서 바로 실행된다.
6. **EC2:** `t4g.small`을 RDS와 같은 AZ에 만들고 탄력적 IP를 연결한다. IAM 역할에는 Session Manager, ECR 읽기, 해당 파라미터 읽기만 허용한다.
7. **실행:** 비밀값을 root만 읽는 파일(`chmod 600`)에 쓰고 컨테이너를 실행한다.
   `docker run -d --restart unless-stopped --env-file <파일> -p 127.0.0.1:8080:8080 <이미지>`
8. **HTTPS:** DuckDNS에 탄력적 IP를 등록한다. EC2 호스트에 Caddy를 설치하고 도메인과 `reverse_proxy 127.0.0.1:8080`을 설정하면 인증서를 자동으로 발급하고 갱신한다.

## 배포 후 확인

- 외부에서 `https://<도메인>`이 응답하고, 비밀키 없는 API 요청은 거부된다.
- 외부에서 RDS 5432와 EC2 8080에 접속할 수 없다.
- RDS 자동 백업이 켜져 있고, 백업에서 새 DB로 복원해 본다. 복원한 DB는 비용이 나오므로 확인 후 지운다.
- 예산 알림 이메일의 수신자가 맞다.
