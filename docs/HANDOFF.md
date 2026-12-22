# 인수인계 (리드용)

## 목표
매일 바뀌는 주제로 아바타 코디와 텍스트 카드를 공유하는 로블록스 풀스크린 SNS

## 확정된 결정
- 개발 방식: GitHub flow, 리드(Claude) + 워커(Claude, 개수 제한 없음), 머지는 사용자가 결정
  - 이유: 독립 작업을 한 번에 끝내기 위해서다. 같은 파일을 건드리는 작업은 동시에 실행하지 않는다
- 코드 주석 금지(docstring은 한 줄까지)
  - 이유: 에이전트가 기존 주석을 읽고 흉내 내며 군더더기 코드를 찍어낸다. "왜"는 PR 설명과 이 문서에 남긴다
- 자동 머지: `docs/`, `chore/` PR 중 코드와 `.github/` 변경이 없으면 CI 통과 시 자동 머지하고 브랜치 삭제
  - 이유: 코드 로직이 없는 PR까지 매번 확인하는 부담을 줄인다. `.github/`는 안전장치 자체라서 사람이 본다
- 핵심 원칙: 인지부채 최소화. 머지되는 코드는 사용자가 전부 설명할 수 있어야 한다
  - 방법: 설계(시그니처+테스트) 사용자 승인 → 150줄 이하 PR → 이해 확인 퀴즈 후 머지 (CLAUDE.md 10~13)
- 검수 워커: 작성 워커의 PR마다 읽기 전용 claude 워커가 `docs/REVIEW.md` 체크리스트로 검수하고, PR 코멘트로 `통과`/`되돌림`을 판정한다
  - 이유: 리드 혼자 PR을 차례로 검토하면 병목이 되고 리드 컨텍스트가 diff로 찬다. 작성 과정을 모르는 새 세션이 diff와 승인된 설계만 보고 판단한다
  - 되돌림은 1번만 한다. 작성과 검수가 끝없이 주고받는 것을 막는다. 검수 통과가 사용자 이해 확인(퀴즈)을 대신하지 않는다
- 모델: 이슈 워커를 뺀 리드, 작성 워커, 검수 워커는 모두 Claude Opus 5.6(`claude-opus-5-6`)
  - 이유: 사용자 결정(2026-12-22). `.claude/settings.json`의 `model`과 워커 실행 명령의 `--model`로 고정한다
  - 작성과 검수의 모델이 같아 같은 실수를 함께 놓칠 수 있다. 사용자 이해 확인을 생략하지 않는다
- 이슈 워커: 작업 이슈는 Claude Sonnet 5.6(`claude-sonnet-5-6`) 워커가 `docs/ISSUES.md`대로 만든다
  - 이유: 사용자 결정(2026-12-22). 정해진 양식으로 기획서를 나누는 일이라 Sonnet으로 충분하다
- `docs/`, `chore/` PR은 워커가 만들지 않는다. 자동 머지 전에 리드가 diff를 확인하고 직접 만든다
- 워커 보고는 리드 터미널 ID를 값으로 적는다. 워커 안의 `$HC_TERMINAL_ID`는 워커 자신이다

- 제품과 기술 결정은 `docs/sns_mvp.md` 8절을 따른다
- 한 저장소에 `backend/`와 `roblox/`를 함께 둔다
  - 이유: API와 로블록스 서버 코드를 한 PR에서 맞춰 바꿀 수 있다

- 데이터 형식은 `docs/api.md`를 따른다. 바꿀 때는 양쪽 담당자가 모두 확인한다
- DB 스키마는 Flyway로 관리한다. 머지된 마이그레이션 파일은 고치지 않고 새 번호로 추가한다
- 백엔드 테스트는 Testcontainers의 `postgres:18-alpine`에서 실행한다. 로컬 `compose.yaml`과 RDS도 PostgreSQL 18로 맞춘다
- 핸들 중복은 미리 조회하지 않고 DB의 `UNIQUE`로 막는다
  - 이유: 조회와 저장 사이에 다른 유저가 먼저 저장할 수 있다
- 역할: 화면 `minstouch`, 연결 `yongtrol`, 데이터 `MICcall2004`. 진행 상황은 GitHub 이슈로 관리한다

## 진행 상황
- [x] 하네스 설치 (harness-init)
- [x] 데이터 형식 합의 (#2)
- [x] DB, 유저 등록 API, 핸들 저장 API (#3, #4, #5)
- [ ] 개발용 AWS 배포 (#6): 구성은 `docs/deploy.md`에 확정, AWS 리소스는 아직 없음
- [x] 2~5단계 이슈 등록 (#20~#72), 진행 상황은 GitHub Projects 2번 보드에서 관리

## 다음 작업
1. #6 배포: AWS CLI 로그인 후 `docs/deploy.md` 순서대로 진행
2. #7~#11 완료 후 1단계 조립 (#12)

## 주의
- 워커 실행: Herdr.app(GUI)에서는 `hc`(herdr-core CLI)를 쓴다. 사용법은 `hc --skill`.
  - 실행: CLAUDE.md 2번의 명령
  - 확인/지시/대기: `hc ls`, `hc read <이름>`, `hc send <이름> "..."`, `hc keys <이름> enter`, `hc wait --children all`
- CI와 편집 후 훅은 백엔드만 테스트한다. Luau 코드는 Studio에서 직접 확인한다
- 비공개 저장소이고 조직이 무료 플랜이라 `main` 보호 규칙이 없다. 직접 푸시하지 않는다
- Colima를 쓰면 백엔드 테스트 전에 `DOCKER_HOST=unix://$HOME/.colima/default/docker.sock`과 `TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE=/var/run/docker.sock`을 설정한다
