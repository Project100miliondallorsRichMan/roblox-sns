# roblox-sns

매일 바뀌는 주제로 아바타 코디와 텍스트 카드를 공유하는 로블록스 풀스크린 SNS

16세 이상을 대상으로 하며, 3D 월드 없이 접속하자마자 피드가 열립니다. 기능 범위, DB, API, 로드맵은 [기획서](docs/sns_mvp.md)에 있습니다.

> 현재는 초기 뼈대 단계입니다. 구현된 기능은 아직 없습니다.

## 구조

```text
backend/   Spring Boot REST API (Java 21)
roblox/    Rojo 프로젝트 (Luau)
docs/      기획서, 인수인계, 검수 지시서
```

로블록스 서버가 유저 요청을 검증한 뒤 백엔드를 호출합니다. 클라이언트는 백엔드에 직접 접근하지 않습니다. DB는 PostgreSQL이며, 백엔드가 시작할 때 Flyway가 스키마를 적용합니다.

## 시작하기

### 백엔드

Java 21과 Docker가 필요합니다. 테스트는 Testcontainers로 임시 PostgreSQL을 띄우므로 Docker가 실행 중이어야 합니다.

```bash
./backend/gradlew -p backend test
```

로컬에서 실행할 때는 접속 정보를 환경변수로 설정하고 `compose.yaml`의 DB를 먼저 띄웁니다. 비밀번호와 비밀키는 원하는 값으로 정합니다. `SERVER_SECRET`은 로블록스 서버가 `X-Server-Secret` 헤더로 보내는 값이며, 없거나 비어 있으면 백엔드가 시작되지 않습니다. 데이터 삭제 웹훅의 서명을 확인하는 `ERASURE_WEBHOOK_SECRET`도 같습니다.

```bash
export DB_URL=jdbc:postgresql://localhost:5432/roblox_sns
export DB_USERNAME=roblox_sns
export DB_PASSWORD=<로컬 비밀번호>
export SERVER_SECRET=<로컬 비밀키>
export ERASURE_WEBHOOK_SECRET=<로컬 웹훅 비밀키>
docker compose up -d
./backend/gradlew -p backend bootRun
```

`docker compose`가 없는 환경에서는 `docker-compose`를 씁니다. 비밀번호는 DB를 처음 만들 때만 적용됩니다. 바꾸려면 `docker compose down -v`로 로컬 데이터를 지우고 다시 띄웁니다.

### 로블록스

[Rojo](https://rojo.space/docs/v7/getting-started/installation/) CLI와 Studio 플러그인이 필요합니다.

```bash
rojo serve roblox/default.project.json
```

Studio에서 Rojo 플러그인의 Connect를 누릅니다. UI(`StarterGui.App`)는 화면마다 `roblox/ui/<화면>.rbxm`에 저장합니다.

- UI를 고칠 때는 플레이를 멈춘 상태에서 `StarterGui.App` 아래의 화면을 고칩니다. 그 화면을 우클릭해 Save to File로 `roblox/ui/`의 같은 이름 파일에 덮어쓰고 커밋합니다.
- `rojo serve`에 연결하면 Studio의 `App`이 저장소 내용으로 바뀝니다. 저장하지 않은 UI 수정은 사라지므로 연결하기 전에 파일로 저장합니다.

Studio에서 로컬 백엔드를 쓰려면 백엔드를 실행하고 Experience Settings → Security에서 다음을 설정합니다.

1. HTTP 요청을 허용합니다.
2. Local Secrets에 `server_secret`을 로컬 `SERVER_SECRET`과 같은 값으로 등록합니다. 도메인은 `localhost`로 합니다.

AWS의 비밀키는 로컬에 쓰지 않습니다. `server_secret`을 등록하지 않으면 백엔드를 호출하지 않고 예시 응답을 씁니다.

## 작업 방식 (GitHub Flow)

1. 최신 `main`에서 브랜치를 만듭니다.
2. 작업하고 테스트를 통과시킨 뒤 푸시합니다.
3. `main`으로 PR을 엽니다. 제목과 설명은 한국어로 씁니다.
4. CI를 통과하면 자동으로 머지됩니다.

| 브랜치 | 용도 | 머지 |
|---|---|---|
| `feat/<이름>` | 기능 추가, 버그 수정 | CI 통과 시 자동 |
| `refactor/<이름>` | 구조 개선 | CI 통과 시 자동 |
| `docs/<이름>` | 문서 | CI 통과 시 자동 |
| `chore/<이름>` | 설정, 잡무 | CI 통과 시 자동 |

- `main`에 직접 푸시하지 않습니다. 보호 규칙이 없으므로 팀원이 직접 지켜야 합니다.
- 한 사람이 기능 하나를 화면부터 DB까지 맡습니다. 담당자는 `[기능]` 상위 이슈에 있습니다.
- `docs/api.md`, DB 마이그레이션, 로그인·권한·데이터 삭제, 유저 정지 여부를 읽는 `UserRepository.java`, `deploy/`, `backend/Dockerfile`, `.github/` 변경은 draft PR로 올리고 팀원 한 명이 확인한 뒤 직접 머지합니다.
- PR은 테스트를 제외하고 150줄 이하로 나눕니다.
- 비밀키는 커밋하지 않습니다. 로블록스에서는 Secrets Store, 백엔드에서는 환경변수를 사용합니다.

## AI 하네스

리드, 작성 워커, 검수 워커는 Claude Opus 5.6(`claude-opus-5-6`)을, 이슈 워커는 Claude Sonnet 5.6(`claude-sonnet-5-6`)을 사용합니다.

- [AGENTS.md](AGENTS.md): 모든 에이전트의 공통 규칙
- [CLAUDE.md](CLAUDE.md): 작업을 나누고 워커를 관리하는 리드의 규칙
- [docs/HANDOFF.md](docs/HANDOFF.md): 결정 사항과 다음 작업
- [docs/REVIEW.md](docs/REVIEW.md): PR을 만들기 전 검수 기준
- [docs/ISSUES.md](docs/ISSUES.md): 작업 이슈 작성 기준

파일을 수정했을 때 `backend/`에 커밋하지 않은 변경이 있으면 훅이 백엔드 테스트를 실행합니다.
