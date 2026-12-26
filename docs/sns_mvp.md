# 로블록스 풀스크린 SNS MVP 프로젝트 인수인계서

> 최종 수정: 2026-12-22. 공식 문서 대조와 팀 결정 사항을 반영했습니다.

## 1. 프로젝트 개요 및 목표

* **프로젝트 형태:** 3D 월드 및 캐릭터 이동 없이, 로블록스 접속 즉시 **풀스크린 인스타그램 스타일로 동작하는 순수 SNS 플랫폼**
* **핵심 전략:** 로블록스를 크로스플랫폼 UI 런타임 및 유저 인증기로 활용하고, 실제 피드·소셜·차단·신고 로직은 외부 백엔드 RDB에서 처리
* **최종 목표:** 실제 로블록스 플랫폼 출시 및 유저 모객, 리텐션 확보
* **타깃 연령:** 16세 이상
* **메인 컨셉(Hook):** 매일 바뀌는 데일리 주제
* **개발 인원:** 3명
* **출시 방식:** 1차와 2차로 나누어 출시

---

## 2. 확정 기술 스택 및 시스템 아키텍처

| 영역 | 확정 기술 | 비고 및 설계 의도 |
|---|---|---|
| **클라이언트 UI** | Roblox Studio GUI | PC 와이드(3단) + 모바일 세로 고정 |
| **코드 / 협업** | **Rojo** + VS Code + Git | UI는 Studio에서 배치하고 `roblox/ui/<화면>.rbxm`으로 저장. 스크립트와 UI를 모두 Rojo로 Git 버전 관리 |
| **백엔드** | **Spring Boot** REST API | 게임용 API, 관리자용 API, 데이터 삭제 웹훅 제공 |
| **DB** | **PostgreSQL** (1차 EC2 Docker, 추후 Amazon RDS 검토) | 숨김 글을 뺀 부분 인덱스, `ON CONFLICT DO NOTHING`, `JSONB`, `pg_trgm` 활용 |
| **배포** | **AWS** | 공개 HTTPS 주소 필요. 1차는 EC2 1대 + S3 주기 백업(7일 보존), 유저 증가 후 RDS 전환 검토 |
| **관리자** | 관리자 웹 | 신고 확인, 숨김 해제, 삭제, 유저 정지, 데일리 주제 등록 |
| **서버 최대 인원** | **34명** | 부하 테스트로 정함(#55, 꾸미기 조회를 넣고 다시 잼). 아래 HTTP 요청 예산을 지키는 값 |
| **피드 갱신** | **25초 주기 서버 폴링** | 전체 탭에만 `"새 게시물"` 배지 표시 |

### 데이터 흐름
1. **Roblox Client (`LocalScript`)**: 기본 HUD 숨김(`SetCoreGuiEnabled(All, false)`), `StarterGui`의 UI를 `PlayerGui`로 복제, 반응형 UI 렌더링
2. **Roblox Server (`Script`)**: 클라이언트 요청 수신(`RemoteEvent`/`RemoteFunction`) → `player.UserId` 추출(위조 방지) → 입력값과 60초 쿨타임 검증 → `TextService` 필터링 → `HttpService`로 외부 API 호출
3. **External Backend**: `X-Server-Secret` 및 `X-Roblox-User-Id` 헤더 검증 → 60초 쿨타임 재검증 → DB 쿼리 및 응답 반환

### 캐릭터 없는 UI 표시
* `Players.CharacterAutoLoads`는 `roblox/default.project.json`에서 `false`로 설정합니다. `LocalScript`에서 설정하지 않습니다.
* 캐릭터가 생성되지 않으면 `StarterGui`의 내용이 `PlayerGui`로 자동 복사되지 않습니다. `StarterPlayerScripts`의 클라이언트 스크립트가 직접 복제해야 하며, 그러지 않으면 빈 화면이 나옵니다.

### HTTP 요청 예산 (서버 최대 34명 기준)
`HttpService` 한도는 게임 서버당 분당 500회이고, 급하지 않은 조회를 늦추는 400회를 기준으로 삼습니다. 34명이 접속하면 **1인당 분당 평균 11회**이므로, 유저 행동마다 API를 호출하면 한도를 넘을 수 있습니다.

* **전체 피드:** 게임 서버가 페이지를 25초간 캐싱하고 모든 유저가 공유합니다. 다음 `cursor`는 차단 필터를 적용하기 전 페이지를 기준으로 정합니다.
* **좋아요:** 화면에는 즉시 반영하고, 게임 서버가 5초 단위로 모아 한 번에 전송합니다. 서버 종료 시 `BindToClose`에서 남은 요청을 전송합니다.
* **내 좋아요 여부:** 여러 유저와 게시물의 조회를 한 요청으로 묶습니다.
* **댓글:** 짧게 캐싱하고, 같은 게시물의 동시 요청은 하나로 합칩니다.
* **프로필:** 팔로우 여부가 보는 유저마다 다르므로 유저끼리 캐시를 공유하지 않습니다. 부하 테스트에서 요청이 가장 많은 조회였습니다.
* **차단 적용:** 캐싱한 피드·댓글·프로필은 게임 서버가 `hiddenUserIds`로 걸러서 보냅니다. 차단/해제 직후 목록을 갱신하고, 나를 차단한 유저가 드러나지 않도록 `hiddenUserIds`는 클라이언트에 보내지 않습니다. 내가 차단한 유저의 목록만 `GetBlocks`로 본인에게 보냅니다.
* **한도 관리:** 분당 요청 수를 기록하고 400회부터 급하지 않은 조회를 늦춥니다. 작성과 신고 요청을 우선합니다.
* **최대 인원:** 활발한 유저를 가정한 부하 테스트(`roblox/tests/load.luau`)에서 꾸미기 조회까지 넣고 100번씩 쟀습니다. 34명은 가장 바쁜 60초에 최대 384회, 한꺼번에 입장할 때 최대 388회였습니다. 35명은 100번 중 1번 최대 402회로 기준을 넘었고, 40명은 최대 439회였습니다. 유저 행동은 가정한 값이므로 출시 뒤 실제 요청 수를 보고 조정합니다.

### 비밀키 관리
* `X-Server-Secret`은 Roblox Secrets Store에 저장하고 `HttpService:GetSecret()`으로 읽습니다. 적용 도메인은 API 도메인으로 제한합니다.
* 코드, Git, `ReplicatedStorage`에 비밀키를 넣지 않습니다.

### Rojo 프로젝트 설정 (`default.project.json`)
> **주의:** `StarterGui.App`은 `roblox/ui/`와 연결되어 있어, 동기화하면 Studio의 `App`이 저장소 내용으로 바뀝니다. Studio에서 고친 화면은 연결하기 전에 `roblox/ui/<화면>.rbxm`으로 저장합니다. 스크립트 폴더 내부에 UI 인스턴스를 중첩하지 않습니다.

> **백업:** UI는 화면마다 `roblox/ui/<화면>.rbxm`으로 Git에 저장합니다. 배포 직전에는 `.rbxl` 파일을 날짜가 들어간 이름으로 팀 공유 저장소에 저장합니다.

```json
{
  "name": "roblox-sns",
  "tree": {
    "$className": "DataModel",
    "HttpService": {
      "$properties": { "HttpEnabled": true }
    },
    "Players": {
      "$properties": { "CharacterAutoLoads": false }
    },
    "ServerScriptService": {
      "$ignoreUnknownInstances": true,
      "Server": { "$path": "src/server" }
    },
    "ReplicatedStorage": {
      "$ignoreUnknownInstances": true,
      "Shared": { "$path": "src/shared" }
    },
    "StarterPlayer": {
      "StarterPlayerScripts": {
        "$ignoreUnknownInstances": true,
        "Client": { "$path": "src/client" }
      }
    },
    "StarterGui": {
      "$ignoreUnknownInstances": true,
      "$properties": { "ScreenOrientation": "Portrait" },
      "App": { "$path": "ui" }
    }
  }
}
```

---

## 3. 기능 범위 및 UI 규격

### 1차 출시
* **계정 & 프로필:** 로블록스 계정·아바타(`rbxthumb://type=AvatarHeadShot`) 자동 연동, 최초 접속 시 전용 `@핸들` 생성, 한 줄 소개(Bio), 3열 게시글 그리드
* **핸들 변경:** 30일에 1회 무료. 최초 설정은 횟수에 포함하지 않음
* **피드 & 반응:** 전체 / 팔로잉 2개 탭(커서 기반 무한 스크롤), 좋아요(낙관적 UI), 댓글 조회·작성·삭제, 팔로우/언팔로우
* **댓글 삭제 권한:** 댓글 작성자와 해당 게시물 작성자
* **게시물 작성:** 아바타 코디 원클릭 발행 + 텍스트 카드(프리셋 배경색 6종 + 중앙 텍스트)
* **데일리 주제:** 하루 1개 주제 표시, 주제에 맞춘 게시물 작성, 오늘의 주제를 누르면 참여 글 모아 보기
* **알림 목록:** 내 글의 좋아요와 댓글, 새 팔로워
* **안전:** 유저 차단(피드·댓글 숨김 + 상호 팔로우 해제), 게시물·댓글·유저 신고
* **관리자 웹:** 신고 목록, 게시물·댓글 숨김 해제와 삭제, 유저 정지와 해제, 데일리 주제 등록

### 2차 출시
* 활동 포인트와 꾸미기 해금(카드 배경·폰트·프로필 테두리)
* 게임 캡처 업로드(`CaptureService`): 보류(사용자 결정, 2026-12-27, #61)
* 유저 검색(`@핸들`)
* 팔로워/팔로잉 목록

### 제외 항목
* **1:1 DM:** 공식 `TextChannel`에는 같은 서버에 접속한 유저만 추가할 수 있어 오프라인 유저나 다른 서버의 유저와 대화할 수 없음
* 에셋 ID 직접 입력, 대댓글, 다중 이미지 캐러셀, 릴스/영상, 스토리, 알고리즘 추천 피드, 해시태그 검색
* TOP 10 랭킹, 게임패스 판매, 유료 핸들 변경권

### 아바타 코디 게시물
* `rbxthumb` 아바타 이미지는 현재 모습을 보여주므로, 유저가 옷을 바꾸면 예전 게시물도 바뀔 수 있습니다. 게시물에는 사용하지 않습니다.
* 발행할 때 서버가 `Players:GetHumanoidDescriptionFromUserIdAsync()`로 착용 정보를 읽고, 체형·색상·의상·액세서리 값을 JSON으로 변환해 `outfit_data`에 저장합니다. `HumanoidDescription` 인스턴스는 그대로 저장할 수 없습니다. 클라이언트가 보낸 착용 정보는 사용하지 않습니다.
* 표시할 때는 저장한 값으로 `HumanoidDescription`을 다시 만들고, `Players:CreateHumanoidModelFromDescriptionAsync()`로 만든 모델을 `ViewportFrame`에 보여줍니다.
* 피드와 3열 그리드에서는 화면에 보이는 게시물만 렌더링합니다. 클라이언트에서의 모델 생성과 저사양 폰 성능은 1단계에서 먼저 확인합니다.

### 활동 포인트와 꾸미기 (2차 출시)
확정한 규칙이며 구현했습니다(#60은 MICcall2004 결정, 2026-12-25. 구현은 #62, #65, #68).

| 활동 | 점수 | 하루 상한 |
|---|---|---|
| 게시물 작성 (종류와 상관없음) | 5점 | 1번 |
| 그날의 주제에 맞춘 게시물 | 추가 10점 | 1번 |
| 다른 유저의 글에 댓글 | 글 작성자 1명마다 1점 | 5명 |
| 좋아요, 팔로우 (한 것과 받은 것) | 0점 | - |

* **하루 상한:** 모두 합쳐 20점입니다. 날짜는 데일리 주제와 같은 UTC 기준이고, 주제 점수는 주제 날짜와 글을 쓴 날짜가 같을 때만 줍니다.
* **계산:** 점수를 따로 저장하지 않고 남아 있는 글과 댓글로 계산합니다. 1차 출시 때의 활동도 셉니다. 꾸미기를 골라도 점수는 줄지 않습니다.
* **삭제와 숨김:** 지워지거나 숨겨진 글과 댓글의 점수는 빠지고, 관리자가 숨김을 해제하면 돌아옵니다. 댓글을 단 글이 지워지면 댓글도 함께 지워져 점수가 빠집니다. 그 글이 숨겨지기만 하면 댓글 점수는 남습니다.
* **해금:** 점수가 필요 점수 이상이면 고를 수 있습니다. 고르는 순간에만 검사하므로, 나중에 점수가 줄어도 이미 올린 글의 배경과 적용한 테두리는 그대로 둡니다.
* **해금 목록:** 이름은 임시입니다. 1차의 배경 6종은 계속 무료이고, 폰트는 첫 목록에 넣지 않습니다.

| 필요 점수 | 꾸미기 | 종류 |
|---|---|---|
| 50점 | `SUNSET` | 카드 배경 |
| 100점 | `SILVER` | 프로필 테두리 |
| 200점 | `NIGHT` | 카드 배경 |
| 300점 | `GOLD` | 프로필 테두리 |

### 반응형 레이아웃 전환 기준 (`ViewportSize.X` 기준 `900px`)
* **PC 와이드 (`>= 900px`):** 좌측 고정 사이드바(`220px`) + 중앙 메인 피드(`max 560px`) + 우측 패널(`280px`, 프로필 요약과 오늘의 주제)
* **모바일 세로 (`< 900px`):** 화면 전체 너비 피드 + 하단 고정 탭바(`60px`)
* **화면 방향:** `StarterGui.ScreenOrientation`을 세로로 설정. 태블릿에서의 동작은 QA에서 확인
* **공통:** `ScreenGui.IgnoreGuiInset = true` 적용 후 상단 로블록스 메뉴 안전 여백(`58px`) 확보

---

## 4. 데이터베이스 스키마 & REST API 명세

### 1차 테이블 (10개)

| 테이블 | 주요 컬럼 | 비고 |
|---|---|---|
| `users` | `roblox_user_id (PK)`, `roblox_username`, `handle (UNIQUE)`, `handle_changed_at`, `bio`, `status ('ACTIVE'\|'SUSPENDED')`, `last_text_submitted_at`, `created_at` | 최초 접속 시 `handle`은 `NULL` → 온보딩 모달 유도 |
| `posts` | `id (PK)`, `author_id (FK)`, `post_type ('OUTFIT'\|'TEXT_CARD')`, `outfit_data (JSONB)`, `bg_preset`, `caption`, `topic_id (FK, NULL 허용)`, `like_count`, `comment_count`, `is_hidden`, `created_at` | 2차에서 `CAPTURE` 유형과 `image_asset_id` 추가 |
| `post_likes` | `post_id`, `user_id` (복합 PK), `created_at` | 중복 좋아요 방지 |
| `comments` | `id (PK)`, `post_id (FK)`, `author_id (FK)`, `content`, `is_hidden`, `created_at` | 정책 준수를 위해 대댓글(`parent_id`) 미포함 |
| `follows` | `follower_id`, `following_id` (복합 PK), `created_at` | 역방향 조회용 `(following_id)` 인덱스 추가 |
| `user_blocks` | `blocker_id`, `blocked_id` (복합 PK), `created_at` | 양방향 숨김 적용 |
| `reports` | `id (PK)`, `reporter_id`, `target_type`, `target_id`, `reason`, `status`, `resolved_by`, `resolved_at`, `created_at` | `UNIQUE (reporter_id, target_type, target_id)` |
| `notifications` | `id (PK)`, `recipient_id (FK)`, `actor_id (FK)`, `type ('LIKE'\|'COMMENT'\|'FOLLOW')`, `post_id`, `read_at`, `created_at` | 본인 행동과 차단한 유저의 알림은 생성하지 않음 |
| `daily_topics` | `id (PK)`, `topic_date (UNIQUE)`, `title`, `created_at` | 날짜 기준은 UTC |
| `admin_accounts` | `id (PK)`, `login_id (UNIQUE)`, `password_hash`, `created_at` | 개인별 계정 사용, 공용 계정 금지 |

### 신고 처리 규칙
* 서로 다른 유저 5명이 신고한 게시물과 댓글은 자동으로 숨깁니다.
* 유저 신고는 자동 제재하지 않고 관리자 웹에서 확인합니다. 관리자가 정지한 유저(`SUSPENDED`)의 작성·좋아요·팔로우 요청은 백엔드가 거부합니다.
* 관리자가 정상으로 판정한 게시물과 댓글은 숨김을 해제하며, 이미 처리한 신고는 누적 수에서 제외합니다.

### 게임용 REST API
* `POST /api/users/sync` — 접속 시 유저 upsert, `@handle` 설정 여부와 `hiddenUserIds`(내가 차단했거나 나를 차단한 유저) 반환
* `PATCH /api/users/me/profile` — `@handle` 등록/변경(정규식 `^[a-z0-9_.]{3,20}$`, 30일 1회) 및 Bio 수정
* `GET /api/users/{handle}` — 프로필 통계 및 3열 게시글 그리드 조회
* `GET /api/posts?tab=ALL|FOLLOWING&cursor={id}&limit=10` — 피드 커서 조회. `ALL`은 모든 유저에게 같은 결과를 반환하고, `FOLLOWING`은 요청 유저 기준으로 차단까지 적용. 선택 파라미터 `topicId`를 넣으면 해당 주제의 글만 반환
* `GET /api/posts/latest-id?tab=ALL` — 25초 서버 폴링 전용 경량 API
* `POST /api/posts` · `DELETE /api/posts/{id}` — 게시물 작성 및 본인 글 삭제
* `POST /api/likes/batch` — `{ userId, postId, liked }` 목록을 한 번에 반영. 최종 상태를 보내므로 재시도해도 결과가 같음
* `POST /api/likes/status` — 여러 유저와 게시물의 좋아요 여부를 한 번에 조회
* `GET /api/posts/{id}/comments` · `POST /api/posts/{id}/comments` — 댓글 조회/작성
* `DELETE /api/comments/{id}` — 댓글 삭제
* `PUT /api/users/{id}/follow` · `DELETE /api/users/{id}/follow` — 팔로우/언팔로우
* `PUT /api/users/{id}/block` · `DELETE /api/users/{id}/block` — 유저 차단/해제
* `POST /api/reports` — 게시물·댓글·유저 신고
* `GET /api/notifications?cursor={id}` · `POST /api/notifications/read` — 알림 조회/읽음 처리
* `GET /api/topics/today` — 오늘의 주제 조회

> 여러 유저를 묶어 보내는 `likes` API는 `X-Roblox-User-Id` 헤더 대신 요청 본문의 `userId`를 사용합니다. 이 값도 게임 서버가 `player.UserId`로만 채웁니다.

### 관리자 및 시스템 API
* `POST /admin/login` — 관리자 로그인
* `GET /admin/reports` · `PATCH /admin/reports/{id}` — 신고 조회/처리
* `PATCH /admin/posts/{id}` · `DELETE /admin/posts/{id}` — 게시물 숨김 해제/삭제
* `PATCH /admin/comments/{id}` · `DELETE /admin/comments/{id}` — 댓글 숨김 해제/삭제
* `PATCH /admin/users/{id}` — 유저 정지/해제
* `POST /admin/topics` — 데일리 주제 등록
* `POST /webhooks/roblox/erasure` — 로블록스 데이터 삭제 요청 수신, 서명 검증 필수

> 관리자 API는 게임용 `X-Server-Secret`으로 접근할 수 없어야 하며, 관리자 로그인 세션으로만 허용합니다.

---

## 5. 로블록스 정책 필수 준수 사항

1. **연령 등급:**
   * 유저가 콘텐츠를 공유하는 게임(Media sharing)은 16세 이상만 이용할 수 있습니다. 이 프로젝트의 최종 분류는 콘텐츠 등급 설문과 심사로 정해집니다.
   * 16세 이상 공개는 첫 질문에만 답해도 되지만, 출시할 때 전체 설문을 제출하고 미디어 공유와 무한 스크롤(Continuous media feed)을 신고합니다. 답변과 순서는 [`RATING.md`](RATING.md)에 있습니다. 기능이 바뀌어 답변이 달라지면 설문을 다시 제출합니다.
   * **위험:** 로블록스는 소셜·커뮤니케이션 앱을 지원하지 않는다고 안내합니다. 고객센터에 미리 문의하지 않고 이 위험을 받아들입니다(사용자 결정, 2026-12-25). 게임 설명은 데일리 주제에 맞춘 코디 참여를 중심으로 씁니다.
   * `PolicyService:GetPolicyInfoForPlayerAsync()`의 `IsContentSharingAllowed`가 `false`인 유저에게는 공유 콘텐츠 기능을 제한합니다.
2. **채팅 금지:**
   * 60초 이내에 대화를 주고받을 수 있는 기능은 채팅으로 분류되며 `TextChatService`를 사용해야 합니다. 1차와 2차 모두 채팅 기능을 만들지 않습니다.
   * 댓글에는 답글 기능을 넣지 않습니다.
3. **텍스트 필터링:**
   * 게시글·댓글·소개글·`@핸들`은 DB 저장 전 로블록스 서버에서 `TextService:FilterStringAsync()` → `GetNonChatStringForBroadcastAsync()`를 적용합니다.
   * 필터링 호출이 실패하면 저장하지 않습니다. `@핸들`은 필터링 결과가 원문과 다르면 거부합니다.
4. **60초 작성 쿨타임:**
   * 게시글·댓글·프로필 수정이 유저당 하나의 60초 쿨타임을 공유합니다. 글 없는 코디 발행과 최초 `@핸들` 설정은 제외합니다.
   * 쿨타임은 저장에 성공했을 때만 시작합니다. 필터링 거부나 핸들 중복으로 실패하면 바로 다시 시도할 수 있습니다.
   * 게임 서버와 백엔드에서 모두 검사합니다. 백엔드는 `last_text_submitted_at`을 원자적으로 갱신해 재접속이나 서버 이동으로 우회하지 못하게 합니다.
5. **외부 이미지 금지:**
   * 기기 사진 업로드나 `EditableImage` 픽셀 우회 렌더링은 구현하지 않습니다.
   * 2차 캡처 업로드는 `CaptureService`만 사용합니다. 유저의 갤러리 권한이 필요하고, 업로드에 몇 분이 걸릴 수 있으며, 검수에서 거부될 수 있습니다. 다른 게임의 캡처를 보여주면 설문의 Cross-experience content도 신고합니다.
6. **유저 ID 위조 방지:**
   * 클라이언트가 보낸 `userId`를 신뢰하지 않고, 서버의 `OnServerEvent(player, ...)`에서 추출한 `player.UserId`만 백엔드로 전달합니다.
7. **탈퇴 유저 데이터 삭제(RTBF):**
   * `Right to Erasure Request` 웹훅을 설정하고, 요청받은 유저의 프로필·게시물·댓글·좋아요·팔로우·차단·신고·알림 데이터를 삭제합니다.
   * 로블록스가 매일 보내는 삭제 요청 메시지도 확인해 누락을 막습니다. 백업 보존 기간은 7일로 하며, 복구 시 백업 이후 삭제 요청된 유저를 다시 삭제합니다.

### 참고 문서
* [채팅 가이드라인](https://create.roblox.com/docs/en-us/chat/guidelines)
* [콘텐츠 등급](https://create.roblox.com/docs/en-us/production/promotion/content-ratings)
* [16세 미만 공개 요건](https://create.roblox.com/docs/en-us/production/publishing/kids-and-select)
* [RTBF](https://create.roblox.com/docs/en-us/production/publishing/RTBF-and-creators)
* [Creator Rewards](https://create.roblox.com/docs/en-us/creator-rewards)
* [추천 시스템](https://create.roblox.com/docs/en-us/discovery)

---

## 6. 출시 및 유저 모객·리텐션 전략

### 1차 출시
* **첫 화면:** 오늘의 주제와 참여 버튼을 바로 보여주고, 코디 또는 텍스트 카드 작성으로 연결합니다.
* **재방문:** 데일리 주제와 알림 목록을 활용합니다.
* **콜드 스타트 방지:** 출시 전 팀원·지인 계정으로 시드(Seed) 게시물 최소 50~100개를 확보하고, 데일리 주제를 최소 2주 치 등록합니다.
* **외부 유입:** 틱톡·유튜브 쇼츠 개발기/시연 영상과 로블록스 공식 **Share Link**를 사용합니다.

### 추천 및 보상 지표
* 추천 시스템은 첫 플레이 이탈률, 유저당 플레이 일수, 유저당 플레이 시간 등을 봅니다. 첫 60초 안에 피드와 오늘의 주제가 보이도록 합니다.
* **일일 참여 보상:** Active Spender(최근 60일 $9.99 이상 결제)가 그날 처음 연 게임 3개 안에 들고, 10분 이상 이용해야 5 Robux가 지급됩니다.
* **Audience Expansion Reward:** 신규 또는 복귀 유저가 유입되어 당일 10분 이상 이용해야 하며, 이후 60일간 평균 DAU 100 이상을 유지해야 합니다.

### 2차 이후
* 활동 포인트로 희귀 카드 배경·폰트·프로필 테두리를 해금합니다.
* 게임패스 판매는 2차 출시 후 유저 반응을 보고 결정합니다.

---

## 7. 단계별 개발 로드맵

기능 범위가 늘어 기존 "약 2주" 일정은 폐기합니다. 기간은 3명이 작업량을 산정한 뒤 정합니다.

### 역할 분담
한 사람이 기능 하나를 화면, 로블록스 서버, 백엔드까지 모두 만듭니다. 담당자는 GitHub의 `[기능]` 상위 이슈에서 정합니다.

### 1차 출시
1. **1단계 — 기반:** Rojo·Git·AWS 환경 세팅, 3D 스폰 제거와 UI 복제, DB 테이블, `/api/users/sync`, `@handle` 온보딩, 코디 렌더링 성능 확인
2. **2단계 — 핵심 기능:** 코디·텍스트 카드 작성, 필터링과 쿨타임, 전체/팔로잉 피드, 좋아요·댓글·팔로우, 데일리 주제
3. **3단계 — 안전과 운영:** 차단, 신고, 자동 숨김, 관리자 웹, 알림, 25초 폴링 배지, RTBF 웹훅
4. **4단계 — 출시 준비:** HTTP 부하 테스트, PC·모바일 QA, 등급 설문, DB 복구 테스트, 시드 콘텐츠 등록

### 2차 출시
5. **5단계:** 포인트와 꾸미기, 캡처 업로드, 유저 검색, 팔로워/팔로잉 목록

---

## 8. 결정 사항

### 확정
| 항목 | 결정 |
|---|---|
| 타깃 연령 | 16세 이상 |
| DM | 제외 |
| 게시물 | 1차 코디·텍스트 카드, 2차 캡처 |
| 메인 컨셉 | 데일리 주제 |
| 백엔드 / DB | Spring Boot / PostgreSQL |
| 배포 | AWS (1차 EC2 1대 + Docker PostgreSQL + S3 7일 백업, 유저 증가 후 RDS 검토) |
| 신고 관리 | 관리자 웹을 1차에 포함 |
| 새 글 배지 | 전체 탭만 |
| 핸들 변경 | 30일 1회 무료 |
| 모바일 화면 | 세로 고정 |
| 개발 인원 | 3명 |
| 2차 포인트의 적립 기준과 악용 방지 방식 | 3절의 [활동 포인트와 꾸미기](#활동-포인트와-꾸미기-2차-출시) (MICcall2004 결정, 2026-12-25) |

### 미정
1. 서버 최대 인원: 34명 (2026-12-27, 꾸미기 조회를 넣은 부하 테스트로 확정)
2. 단계별 기간
3. AWS 월 예산의 팀 최종 확인 (현재 개발·1차 운영 기준은 `docs/deploy.md` 참고, 백업 보존 기간은 7일로 확정)
