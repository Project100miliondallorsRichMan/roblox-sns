# 데이터 형식

화면, 로블록스 서버, 백엔드가 주고받는 형식입니다. 바꿀 때는 이 형식을 쓰는 다른 기능 담당자 한 명이 확인합니다.

현재 범위는 1단계(유저 등록, 핸들 설정)와 2단계(게시물, 피드, 좋아요, 댓글, 팔로우, 프로필, 오늘의 주제), 3단계 중 관리자 API와 차단, 5단계(2차 출시) 중 유저 검색과 팔로우 목록입니다.

3단계의 신고, 알림, 새 글 배지, 데이터 삭제 웹훅도 포함합니다.

꾸미기(2차 출시)와 차단 목록은 형식을 확정했지만 아직 구현하지 않았습니다(MICcall2004 결정, 2026-12-25).

`추천안`으로 표시한 게임 캡처(2차 출시)는 아직 확정하거나 구현하지 않은 제안입니다.

## 백엔드 API

로블록스 서버만 호출합니다. 요청과 응답 본문은 JSON입니다.

### 공통 헤더

| 헤더 | 값 |
|---|---|
| `Content-Type` | `application/json` |
| `X-Server-Secret` | Secrets Store에서 읽은 비밀키 |
| `X-Roblox-User-Id` | 서버가 `player.UserId`로 채운 값을 문자열로 보냄. 클라이언트가 보낸 값은 쓰지 않음 |

유저 ID는 32비트 범위를 넘으므로 백엔드는 `long`과 `BIGINT`를 사용합니다.

- `GET` 요청에는 본문이 없습니다. 보내는 값은 쿼리 파라미터입니다.
- 돌려줄 값이 없는 성공 응답도 `200`과 `{}`를 보냅니다. 로블록스 서버는 본문이 JSON 객체가 아니면 실패로 처리합니다.
- 본문의 `userId`도 로블록스 서버가 `player.UserId`로만 채웁니다.

### 오류 응답

상태 코드와 함께 아래 본문을 보냅니다. `code` 값은 [오류 코드](#오류-코드) 표를 따릅니다.

```json
{ "code": "HANDLE_TAKEN" }
```

### `POST /api/users/sync`

접속한 유저를 등록하거나 이름을 갱신합니다. 같은 요청을 여러 번 보내도 결과가 같습니다.

요청

```json
{ "username": "blox_minsu" }
```

응답 `200`

```json
{ "handle": null, "hiddenUserIds": [123, 456] }
```

- `handle`: 아직 정하지 않았으면 `null`
- `hiddenUserIds`: 내가 차단했거나 나를 차단한 유저. 없으면 `[]`. **로블록스 서버에만 보관하고 클라이언트에 보내지 않습니다.**

### `PATCH /api/users/me/profile`

핸들을 처음 정하거나 바꾸고, 소개글(`bio`)을 수정합니다. 한 번에 하나만 보냅니다. 핸들 형식은 `^[a-z0-9_.]{3,20}$`입니다.

요청

```json
{ "handle": "minsu_01" }
```

```json
{ "bio": "코디 기록장" }
```

응답 `200`

```json
{ "handle": "minsu_01", "bio": "코디 기록장" }
```

- 최초 설정에는 30일 제한과 60초 쿨타임을 적용하지 않고, `handle_changed_at`과 `last_text_submitted_at`도 기록하지 않습니다.
- 현재 핸들과 같은 값을 보내면 아무것도 바꾸지 않고 `200`을 보냅니다.
- 오류가 겹치면 `INVALID_HANDLE` 또는 `INVALID_TEXT` → `USER_NOT_FOUND` → `ACCOUNT_SUSPENDED` → `HANDLE_CHANGE_LIMIT` → `TEXT_COOLDOWN` → `HANDLE_TAKEN` 순서로 먼저 해당하는 하나만 보냅니다.
- `bio`에 빈 문자열을 보내면 소개글을 지웁니다. 소개글을 정한 적이 없으면 응답의 `bio`는 `null`입니다.

### 게시물과 댓글 형식

게시물(`Post`)

```json
{
  "id": 101,
  "authorId": 123,
  "authorHandle": "minsu_01",
  "type": "TEXT_CARD",
  "outfit": null,
  "bgPreset": "MINT",
  "caption": "오늘은 초록",
  "topicId": 7,
  "likeCount": 3,
  "commentCount": 1,
  "createdAt": 1766448000
}
```

- `type`: `OUTFIT`이면 `outfit`이 있고 `bgPreset`은 `null`입니다. `TEXT_CARD`는 반대입니다.
- `bgPreset`: `CORAL`, `AMBER`, `MINT`, `SKY`, `LAVENDER`, `CHARCOAL`. 실제 색은 화면이 정합니다.
- `caption`: 카드의 중앙 텍스트와 코디 설명에 함께 씁니다. 텍스트 카드는 필수이고, 코디는 `null`일 수 있습니다.
- `topicId`: 주제에 참여하지 않은 글은 `null`입니다.
- `createdAt`: 초 단위 Unix 시각입니다.

댓글(`Comment`)

```json
{ "id": 55, "authorId": 123, "authorHandle": "minsu_01", "content": "예뻐요", "createdAt": 1766448000 }
```

글자 수는 코드 포인트로 셉니다(Luau `utf8.len`, Java `codePointCount`).

| 값 | 길이 |
|---|---|
| `caption` | 1~150자 |
| `content` | 1~100자 |
| `bio` | 0~80자, 줄바꿈 없음 |

공백만 있는 `caption`과 `content`는 `INVALID_TEXT`입니다.

### 코디 형식 (잠정)

`outfit`은 #11의 측정 결과에 따라 바뀔 수 있습니다. 로블록스 서버가 `HumanoidDescription`에서 읽어 만들고, 백엔드는 그대로 저장합니다.

```json
{
  "scales": { "HeightScale": 1, "WidthScale": 1, "DepthScale": 1, "HeadScale": 1, "BodyTypeScale": 0.3, "ProportionScale": 0 },
  "bodyParts": { "Head": 0, "Face": 0, "Torso": 0, "LeftArm": 0, "RightArm": 0, "LeftLeg": 0, "RightLeg": 0 },
  "colors": { "HeadColor": "F5CD30", "TorsoColor": "F5CD30", "LeftArmColor": "F5CD30", "RightArmColor": "F5CD30", "LeftLegColor": "F5CD30", "RightLegColor": "F5CD30" },
  "clothes": { "Shirt": 0, "Pants": 0, "GraphicTShirt": 0 },
  "accessories": [
    { "assetId": 1, "type": "Hat", "isLayered": false, "position": [0, 0, 0], "rotation": [0, 0, 0], "scale": [1, 1, 1] },
    { "assetId": 2, "type": "Jacket", "isLayered": true, "order": 1, "position": [0, 0, 0], "rotation": [0, 0, 0], "scale": [1, 1, 1] }
  ],
  "makeup": [{ "assetId": 3, "type": "Lip", "order": 1 }]
}
```

`position`, `rotation`, `scale`은 `[x, y, z]` 배열입니다. 액세서리의 `order`는 겹쳐 입는 옷(`isLayered`가 `true`)에만 있습니다. 메이크업이 없으면 `makeup`은 빈 배열입니다.

### 조회 API

목록은 `id`가 큰 순서(최신순)이고, `cursor`보다 `id`가 작은 항목을 보냅니다. 첫 페이지는 `cursor`를 뺍니다. `nextCursor`가 `null`이면 마지막 페이지입니다. 숨김 글과 숨김 댓글은 보내지 않습니다. `limit`은 최대 50이고, 넘으면 `INVALID_REQUEST`입니다.

| API | 쿼리 파라미터 | 응답 `200` |
|---|---|---|
| `GET /api/topics/today` | 없음 | `{ "topic": { "id": 7, "title": "초록색 코디" } }`, 없으면 `{ "topic": null }` |
| `GET /api/posts` | `tab`, `cursor`, `limit`(기본 10), `topicId` | `{ "posts": [Post], "nextCursor": 92 }` |
| `GET /api/posts/latest-id` | `tab=ALL` | `{ "latestId": 101 }`, 글이 없으면 `{ "latestId": null }` |
| `GET /api/posts/{id}/comments` | `cursor`, `limit`(기본 20) | `{ "comments": [Comment], "nextCursor": null }` |
| `GET /api/users/{handle}` | `cursor`, `limit`(기본 12) | 아래 프로필 |

```json
{
  "userId": 123, "handle": "minsu_01", "bio": null,
  "postCount": 12, "followerCount": 30, "followingCount": 5,
  "isFollowing": false,
  "posts": [], "nextCursor": null
}
```

- `tab=ALL`과 댓글은 모든 유저에게 같은 결과를 보냅니다. `tab=FOLLOWING`은 요청 유저가 팔로우한 유저의 글만 보내고 차단까지 적용합니다.
- `topicId`는 `tab=ALL`에만 씁니다.
- `latest-id`는 새 글이 있는지 확인할 때 씁니다. 숨김 글을 뺀 가장 최근 글의 `id`이고, `tab=ALL`만 받습니다.
- 좋아요 여부는 게시물에 넣지 않고 `POST /api/likes/status`로 따로 조회합니다.
- 프로필은 `isFollowing`이 보는 유저마다 다르므로 유저끼리 캐시를 공유하지 않습니다.

### 작성·삭제 API

| API | 요청 | 응답 `200` |
|---|---|---|
| `POST /api/posts` | `{ "type", "outfit", "bgPreset", "caption", "topicId" }` | `Post` |
| `DELETE /api/posts/{id}` | 없음 | `{}` |
| `POST /api/posts/{id}/comments` | `{ "content" }` | `Comment` |
| `DELETE /api/comments/{id}` | 없음 | `{}` |
| `PUT /api/users/{id}/follow` | 없음 | `{}` |
| `DELETE /api/users/{id}/follow` | 없음 | `{}` |
| `PUT /api/users/{id}/block` | 없음 | `{ "hiddenUserIds": [123] }` |
| `DELETE /api/users/{id}/block` | 없음 | `{ "hiddenUserIds": [123] }` |
| `POST /api/likes/batch` | `{ "likes": [{ "userId": 123, "postId": 101, "liked": true }] }` | `{}` |
| `POST /api/likes/status` | `{ "items": [{ "userId": 123, "postId": 101 }] }` | `{ "liked": [{ "userId": 123, "postId": 101 }] }` |

- 오류가 겹치면 `INVALID_REQUEST` 또는 `INVALID_TEXT` → `USER_NOT_FOUND` → `ACCOUNT_SUSPENDED` → `NOT_FOUND` → `TEXT_COOLDOWN` 순서로 먼저 해당하는 하나만 보냅니다.
- 핸들이 없는 유저의 게시물과 댓글 작성은 `INVALID_REQUEST`로 거부합니다.
- 게시물은 작성자만, 댓글은 댓글 작성자와 게시물 작성자만 삭제할 수 있습니다. 대상이 없거나 권한이 없으면 `NOT_FOUND`를 보냅니다.
- 차단 관계인 유저의 글에 댓글을 쓰거나 그 유저를 팔로우하면 `NOT_FOUND`를 보냅니다.
- 없는 주제와 아직 시작하지 않은 주제의 `topicId`, 자기 자신 팔로우는 `INVALID_REQUEST`입니다.
- 게시물, 댓글, 소개글, 핸들 변경은 60초 쿨타임을 공유합니다. 저장에 성공했을 때만 시작하고, 글 없는 코디 발행은 제외합니다.
- 팔로우와 좋아요는 같은 요청을 다시 보내도 결과가 같습니다.
- 차단과 해제도 같은 요청을 다시 보내도 결과가 같습니다. 차단하면 서로의 팔로우를 모두 지우고, 해제해도 팔로우는 되살리지 않습니다.
- 차단과 해제의 응답은 갱신된 `hiddenUserIds`입니다. 로블록스 서버가 저장한 목록에 반영하는 방법은 [차단, 신고, 알림, 새 글 배지](#차단-신고-알림-새-글-배지)를 따릅니다. 해제해도 상대가 나를 차단했으면 그 유저가 남습니다.
- 자기 자신의 차단과 해제는 `INVALID_REQUEST`, 없는 유저의 차단은 `NOT_FOUND`입니다. 없는 유저의 해제는 성공입니다. 정지된 유저도 차단하고 해제할 수 있습니다.
- `likes` API는 `X-Roblox-User-Id`를 사용하지 않습니다. `likes/batch`는 없는 게시물, 정지된 유저, 차단 관계인 항목만 건너뛰고 나머지를 반영합니다. `likes/status`는 좋아요한 항목만 돌려줍니다. `likes`와 `items`는 각각 최대 1000개이고, 넘으면 `INVALID_REQUEST`입니다. 로블록스 서버는 1000개씩 나눠 보냅니다.

### 유저 검색과 팔로우 목록 (2차 출시)

| API | 쿼리 파라미터 | 응답 `200` |
|---|---|---|
| `GET /api/users` | `query`, `limit`(기본 20) | `{ "users": [{ "userId": 123, "handle": "minsu_01" }] }` |
| `GET /api/users/{id}/followers` | `cursor`, `limit`(기본 20) | `{ "users": [{ "userId": 123, "handle": "minsu_01" }], "nextCursor": null }` |
| `GET /api/users/{id}/following` | `cursor`, `limit`(기본 20) | `{ "users": [{ "userId": 123, "handle": "minsu_01" }], "nextCursor": null }` |

- `query`는 핸들의 일부이고 형식은 `^[a-z0-9_.]{1,20}$`입니다. 형식이 다르면 `INVALID_REQUEST`입니다.
- 검색 결과는 `query`와 비슷한 순서로 최대 `limit`개만 보내고, 다음 페이지는 없습니다.
- 검색 경로는 `/api/users/{handle}`과 겹치지 않도록 `/search`를 쓰지 않습니다.
- 팔로우 목록은 `userId`가 큰 순서이고, `cursor`는 이전 페이지의 마지막 `userId`입니다. `nextCursor`가 `null`이면 마지막 페이지입니다.
- `limit`은 최대 50이고, 넘으면 `INVALID_REQUEST`입니다.
- 셋 다 `X-Roblox-User-Id`의 유저가 차단했거나 그 유저를 차단한 유저를 뺍니다. 핸들이 없는 유저도 뺍니다.
- 없는 유저나 차단 관계인 유저의 팔로우 목록을 조회하면 `NOT_FOUND`를 보냅니다.

### 차단 목록 (아직 구현하지 않음)

| API | 쿼리 파라미터 | 응답 `200` |
|---|---|---|
| `GET /api/users/me/blocks` | `cursor`, `limit`(기본 20) | `{ "users": [{ "userId": 123, "handle": "minsu_01" }], "nextCursor": null }` |

- 순서, `cursor`, `nextCursor`, `limit` 규칙은 [팔로우 목록](#유저-검색과-팔로우-목록-2차-출시)과 같고, 핸들이 없는 유저도 똑같이 뺍니다.
- `X-Roblox-User-Id`의 유저가 차단한 유저만 보냅니다. 상대만 나를 차단했으면 넣지 않습니다. 서로 차단했으면 내가 차단한 유저이므로 넣되, 상대도 나를 차단했다는 사실은 알리지 않습니다.
- 정지된 유저도 조회할 수 있습니다.

### 꾸미기 (2차 출시)

확정한 형식이며 아직 구현하지 않았습니다(#61). 아래 값은 2차 출시에 추가되며, 그 전까지는 위에 적은 형식이 그대로 맞습니다. 점수와 해금 목록은 [기획서](sns_mvp.md#활동-포인트와-꾸미기-2차-출시)를 따릅니다.

| API | 2차 출시에 추가되는 요청 | 응답 `200` |
|---|---|---|
| `GET /api/users/me/decorations` | 새 API, 보내는 값 없음 | 아래 꾸미기 목록 |
| `PATCH /api/users/me/profile` | `{ "border": "SILVER" }` | 지금 응답에 `"border": "SILVER"` 추가 |
| `POST /api/posts` | `TEXT_CARD`의 `bgPreset`에 `SUNSET`, `NIGHT` 허용 | `Post` |
| `GET /api/users/{handle}` | 없음 | 지금 프로필에 `"border": "SILVER"` 추가 |

```json
{
  "points": 51,
  "decorations": [
    { "type": "BACKGROUND", "name": "SUNSET", "requiredPoints": 50 },
    { "type": "BORDER", "name": "SILVER", "requiredPoints": 100 },
    { "type": "BACKGROUND", "name": "NIGHT", "requiredPoints": 200 },
    { "type": "BORDER", "name": "GOLD", "requiredPoints": 300 }
  ]
}
```

- `decorations`는 점수와 관계없이 해금 목록 전체입니다. 화면은 `points`와 `requiredPoints`를 비교해 잠금을 표시합니다.
- 백엔드는 글을 올리거나 테두리를 적용할 때 점수를 다시 검사합니다. 모자라면 `DECORATION_LOCKED`, 없는 이름이면 `INVALID_REQUEST`입니다. 이미 저장한 배경과 테두리는 다시 검사하지 않습니다.
- `border`도 `handle`, `bio`와 함께 보내지 않습니다. 빈 문자열을 보내면 점수와 관계없이 테두리를 뺍니다. 테두리가 없으면 응답은 `null`입니다.
- 테두리는 글이 아니므로 60초 쿨타임을 검사하지도 시작하지도 않습니다.
- 테두리는 프로필에만 보여주고 `Post`에는 넣지 않습니다.
- 정지된 유저는 조회만 할 수 있습니다.
- 백엔드는 `DECORATION_LOCKED`를 `ACCOUNT_SUSPENDED` 다음, `TEXT_COOLDOWN` 앞에 검사합니다.

### 게임 캡처 (2차 출시, 추천안)

추천안이며 아직 구현하지 않았습니다(#61). 확정하기 전까지는 위에 적은 형식이 그대로 맞습니다. 로블록스 기능은 2026-12-26에 공식 문서로만 확인했고 실제 게임에서 시험하지 않았습니다.

| API | 추가되는 요청 | 응답 `200` |
|---|---|---|
| `POST /api/posts` | `type`에 `CAPTURE` 허용, `imageAssetId` 추가 | `Post` |
| `Post`를 보내는 모든 조회 API | 없음 | `Post`에 `imageAssetId` 추가 |
| `GET /admin/reports` | 없음 | 신고에 `targetImageAssetId` 추가 |

```json
{ "type": "CAPTURE", "imageAssetId": 1234567890, "outfit": null, "bgPreset": null, "caption": null, "topicId": 7 }
```

| `type` | `imageAssetId` | `outfit` | `bgPreset` | `caption` |
|---|---|---|---|---|
| `CAPTURE` | 필수 | `null` | `null` | `null` 가능 |
| `OUTFIT` | `null` | 필수 | `null` | `null` 가능 |
| `TEXT_CARD` | `null` | `null` | 필수 | 필수 |

- `imageAssetId`는 1 이상 2^53 이하의 정수입니다. DB에는 `image_asset_id`(`BIGINT`)로 저장합니다.
- `type`, `imageAssetId`, `outfit`, `bgPreset`이 표와 다르면 `INVALID_REQUEST`, `caption`이 표나 길이 제한과 다르면 `INVALID_TEXT`입니다. 백엔드의 오류 우선순위는 [작성·삭제 API](#작성삭제-api)와 같습니다.
- `targetImageAssetId`는 신고 대상이 캡처 글일 때만 있고, 나머지는 `null`입니다. 글 없는 캡처는 `targetText`가 `null`이므로 관리자가 대상을 확인하는 데 필요합니다.

#### 촬영부터 게시까지

업로드와 검수 상태는 화면의 메모리에만 둡니다. 백엔드에는 업로드에 성공한 글만 저장하므로 대기 상태 컬럼과 API를 만들지 않습니다.

1. 화면이 [`TakeScreenshotCaptureAsync`](https://create.roblox.com/docs/en-us/reference/engine/classes/CaptureService#TakeScreenshotCaptureAsync)로 촬영합니다. `CaptureScreenshot`으로 찍은 이미지는 업로드할 수 없습니다.
2. `PromptCaptureGalleryPermissionAsync`로 갤러리 권한을 요청합니다. 거부하면 작성 화면으로 돌아갑니다.
3. `StartUploadCaptureAsync`로 업로드를 시작하고 받은 `token`을 보관합니다. 다른 화면으로 이동해도 유지합니다.
4. `CheckUploadCaptureStatusAsync`를 끝날 때까지 반복해서 호출합니다. 몇 분이 걸릴 수 있습니다.
5. `Success`와 함께 받은 에셋 ID로 `CreatePost`를 호출합니다. 로블록스 서버가 검증한 뒤 백엔드에 저장합니다.

화면은 [`UploadCaptureResult`](https://create.roblox.com/docs/en-us/reference/engine/enums/UploadCaptureResult)를 아래처럼 처리합니다. `Success`가 아니면 `CreatePost`를 호출하지 않습니다.

| 결과 | 화면 상태 |
|---|---|
| `UploadPending` | 업로드 대기 |
| `Success` | 게시 요청 |
| `CaptureModerated` | 검수 거부. 같은 캡처를 다시 올리지 않음 |
| `NeedPermission` | 권한 필요 |
| `UploadQuotaReached` | 업로드 한도 초과 |
| `CaptureNotInGallery`, `IneligibleCapture`, `UploadFailed` | 업로드 실패. 다시 촬영하도록 안내 |

- `CreatePost`가 실패하면 화면은 에셋 ID를 유지하고, 다시 업로드하지 않고 글만 고쳐 다시 요청합니다.
- `token`을 저장하지 않으므로 업로드 중에 게임을 나가면 이어서 게시하지 않습니다.

#### 에셋 ID 검증

**클라이언트가 보낸 에셋 ID가 `CaptureService`로 만든 캡처인지 서버가 증명하는 공식 API는 찾지 못했습니다.** 업로드와 상태 확인은 클라이언트 전용이고, `token`을 서버에서 확인하는 방법도 문서에 없습니다. 화면이 보낸 업로드 결과는 위조할 수 있으므로 믿지 않습니다.

로블록스 서버는 저장하기 직전에 [`MarketplaceService:GetProductInfoAsync`](https://create.roblox.com/docs/en-us/reference/engine/classes/MarketplaceService)로 아래를 모두 확인합니다. 하나라도 다르거나 조회에 실패하면 저장하지 않고 `SERVER_ERROR`를 보냅니다.

- `Creator.CreatorType`이 `User`이고 `Creator.CreatorTargetId`가 `player.UserId`와 같음
- `AssetTypeId`가 캡처의 에셋 유형과 같음

이 검사는 다른 유저의 에셋을 막지만, **유저가 자기 계정에 따로 올린 이미지는 막지 못합니다.**

Open Cloud [`GetAsset`](https://create.roblox.com/docs/en-us/cloud/reference/features/assets#Assets_GetAsset)은 `HttpService`로 부를 수 있고 응답에 `creatingUniverseId`와 `moderationState`가 있습니다. 캡처에도 값이 채워진다면 이 게임에서 만들었고 `Approved`인 에셋만 받도록 강화할 수 있습니다. 다른 유저의 에셋을 우리 API 키로 읽을 수 있는지는 문서에서 확인하지 못했습니다.

#### Remote와 기존 규칙

- 새 Remote와 오류 코드는 없습니다. `CreatePost`에 `imageAssetId`를 더하고, 화면은 `CAPTURE`일 때만 보냅니다.
- `CreatePost`는 `CONTENT_SHARING_NOT_ALLOWED` → 값의 형식(`SERVER_ERROR`) → `INVALID_TEXT` → `TEXT_COOLDOWN` → `TEXT_FILTERED` → 에셋 ID 검증(`SERVER_ERROR`) 순서로 검사한 뒤 백엔드를 호출합니다.
- 글이 있는 캡처는 60초 쿨타임을 공유합니다. 글 없는 캡처는 글 없는 코디처럼 60초 쿨타임에서 빼고, 로블록스 서버가 둘을 합쳐 10초 제한(`TEXT_COOLDOWN`)을 적용합니다.
- `canShareContent`가 `false`이면 `CreatePost`를 거부합니다. 업로드는 서버를 거치지 않으므로 화면이 촬영과 업로드 버튼도 숨깁니다.
- 신고와 자동 숨김은 `targetType`이 `POST`인 기존 규칙을 그대로 씁니다. 숨긴 캡처 글은 조회 API에서 빠집니다.
- 글 삭제와 데이터 삭제 웹훅은 백엔드의 글과 `image_asset_id`를 지웁니다. 로블록스에 올라간 에셋은 지우지 않습니다.

#### 정해야 할 것

- 자기 계정에 따로 올린 이미지를 막지 못하는 한계를 받아들일지. 받아들이지 않으면 `GetAsset` 시험에 성공하기 전까지 캡처를 출시하지 않습니다. #66의 완료 조건과 기획서의 외부 이미지 금지에 걸리므로 #66보다 먼저 정합니다.
- 캡처 에셋의 제작자가 업로드한 유저인지와 `AssetTypeId` 값. Open Cloud의 유형 목록에는 `Image`와 `Screenshot`이 모두 있습니다. 제작자가 유저가 아니면 위 검증을 쓸 수 없습니다.
- `GetAsset`으로 캡처를 읽을 수 있는지와 `creatingUniverseId`, `moderationState`가 채워지는지.
- 업로드 전에 `PromptSaveCapturesToGallery`로 저장해야 하는지. `StartUploadCaptureAsync`는 갤러리에 있는 캡처를 요구하지만, `UploadCaptureAsync`의 예제는 저장하지 않고 올립니다.
- `Success`가 검수 완료를 뜻하는지, 다른 유저에게도 이미지가 보이는지, 게시한 뒤 제재된 이미지를 화면에 어떻게 표시할지.
- 다시 접속한 뒤에도 `token`이 유효한지. 유효하면 저장해 두고 이어서 게시할지 정합니다.
- 무엇을 촬영할지. 기본값 `UICaptureMode.None`은 UI 없이 3D 장면만 찍습니다. 다른 게임의 캡처까지 받으면 등급 설문의 Cross-experience content가 **예**로 바뀝니다(#71).
- 관리자 웹에서 `targetImageAssetId`의 이미지를 보는 방법.

### 신고와 알림

| API | 요청 | 응답 `200` |
|---|---|---|
| `POST /api/reports` | `{ "targetType": "POST", "targetId": 101, "reason": "SPAM" }` | `{}` |
| `GET /api/notifications` | 쿼리 `cursor`, `limit`(기본 20) | 아래 알림 목록 |
| `POST /api/notifications/read` | `{ "lastId": 88 }` | `{}` |
| `POST /api/notifications/unread` | `{ "userIds": [123, 456] }` | `{ "userIds": [123] }` |

- 오류가 겹치면 `INVALID_REQUEST` → `USER_NOT_FOUND` → `NOT_FOUND` → `ALREADY_REPORTED` 순서로 먼저 해당하는 하나만 보냅니다.
- 정지된 유저도 신고, 알림 조회와 읽음 처리는 할 수 있습니다.

신고

- `targetType`은 `POST`, `COMMENT`, `USER`이고, `targetId`는 각각 게시물 ID, 댓글 ID, 유저 ID입니다.
- `reason`은 아래 값 중 하나입니다. 직접 입력한 글은 받지 않습니다.

| `reason` | 뜻 |
|---|---|
| `INAPPROPRIATE` | 부적절한 내용 |
| `HARASSMENT` | 괴롭힘 |
| `SPAM` | 스팸 |
| `PERSONAL_INFO` | 개인정보 노출 |
| `OTHER` | 기타 |

- 같은 대상을 다시 신고하면 새로 저장하지 않고 `ALREADY_REPORTED`를 보냅니다. 관리자가 이미 처리한 신고도 같습니다.
- 대상이 없거나 숨김 상태이면 `NOT_FOUND`, 자기 자신이나 자기 글을 신고하면 `INVALID_REQUEST`입니다.
- 서로 다른 유저 5명의 `OPEN` 신고가 쌓인 게시물과 댓글은 자동으로 숨깁니다. 유저 신고는 자동 제재하지 않습니다.
- 게시물의 `comment_count`는 숨기지 않은 댓글 수입니다. 댓글을 숨기거나, 숨김을 해제하거나, 삭제하면 다시 셉니다.

알림

```json
{
  "notifications": [{
    "id": 88, "type": "LIKE", "actorId": 123, "actorHandle": "minsu_01",
    "postId": 101, "postCaption": "오늘은 초록", "read": false, "createdAt": 1766448000
  }],
  "nextCursor": null
}
```

- `type`: `LIKE`, `COMMENT`, `FOLLOW`. `FOLLOW`이면 `postId`와 `postCaption`은 `null`입니다.
- `postCaption`: 알림이 달린 내 글의 `caption`입니다. 설명이 없는 코디는 `null`입니다.
- 순서, `cursor`, `nextCursor`, `limit` 규칙은 [조회 API](#조회-api)와 같습니다.
- 본인 행동과 차단 관계인 유저의 알림은 만들지 않습니다. 알림이 생긴 뒤에 차단 관계가 된 유저와 핸들이 없는 유저, 숨김 상태인 글의 알림은 목록에서 뺍니다. 차단이나 숨김이 풀리면 다시 보냅니다.
- 같은 유저가 같은 글에 누른 좋아요와 같은 유저의 팔로우는 취소했다가 다시 해도 알림을 한 번만 만듭니다.
- 게시물을 삭제하면 그 글의 알림도 지웁니다. 댓글을 삭제하거나 좋아요와 팔로우를 취소해도 알림은 남습니다.
- `POST /api/notifications/read`는 내 알림 중 `id`가 `lastId` 이하인 것을 모두 읽음으로 바꿉니다. 같은 요청을 다시 보내도 결과가 같습니다.
- `POST /api/notifications/unread`는 보낸 유저 중 읽지 않은 알림이 있는 유저만 돌려줍니다. 목록에서 빼는 알림은 세지 않습니다. `X-Roblox-User-Id`를 사용하지 않습니다. `userIds`는 1~100개이고, 비었거나 넘으면 `INVALID_REQUEST`입니다.

## 데이터 삭제 웹훅

`POST /webhooks/roblox/erasure`는 로블록스만 호출합니다. Creator Hub에서 `Right to Erasure Request` 웹훅과 비밀키를 등록합니다. `X-Server-Secret`과 관리자 세션은 쓰지 않고 서명으로만 확인합니다.

요청

```json
{
  "NotificationId": "string",
  "EventType": "RightToErasureRequest",
  "EventTime": "2023-12-30T16:24:24.2118874Z",
  "EventPayload": { "UserId": 1, "GameIds": [1234, 2345] }
}
```

`GameIds`는 유저가 접속한 게임의 시작 장소(Start Place) ID 목록입니다.

응답 `200`

```json
{}
```

### 서명 검증

`roblox-signature` 헤더의 형식은 `t=<timestamp>,v1=<signature>`이고, `t`는 초 단위 Unix 시각입니다.

1. `t` 값, `.`, 요청 본문을 이어 붙입니다. 본문은 다시 만들지 않고 받은 그대로 씁니다.
2. 웹훅 비밀키로 HMAC-SHA256을 계산하고 Base64로 바꿔 `v1`과 비교합니다.
3. `t`가 현재 시각과 600초 넘게 차이 나면 거부합니다.

헤더나 `v1`이 없거나, 서명이 틀리거나, 시간이 지난 요청에는 `UNAUTHORIZED`를 보내고 아무것도 지우지 않습니다.

### 처리와 삭제 범위

- `EventType`이 `RightToErasureRequest`일 때만 지웁니다. 테스트 알림(`SampleNotification`)에는 테스트한 사람의 실제 `UserId`가 들어 있으므로 지우지 않고 `200`을 보냅니다. 그 밖의 `EventType`도 같습니다.
- 서명은 맞지만 본문이 JSON이 아니거나 `EventPayload.UserId`가 정수가 아니면 `INVALID_REQUEST`를 보냅니다.
- 삭제를 모두 끝낸 뒤 `200`을 보냅니다. 로블록스는 5초 안에 `2XX` 응답을 요구합니다.
- 이미 지웠거나 등록된 적이 없는 유저이면 `200`을 보냅니다.
- 정지된 유저도 똑같이 지웁니다. 삭제 뒤 다시 접속하면 새 유저로 등록하며, 정지도 함께 사라집니다.
- `EventPayload.UserId`의 유저에 대해 아래를 한 번에 지웁니다. 도중에 실패하면 모두 되돌립니다.

| 데이터 | 지우는 범위 |
|---|---|
| 유저 | 이름, 핸들, 소개글을 포함한 유저 정보 전체 |
| 게시물 | 유저가 쓴 글과 그 글에 달린 댓글, 좋아요, 알림. 글과 그 댓글들의 신고도 지움 |
| 댓글 | 유저가 다른 글에 쓴 댓글과 그 댓글의 신고. 글의 `comment_count`를 맞춤 |
| 좋아요 | 유저가 다른 글에 누른 좋아요. 글의 `like_count`를 맞춤 |
| 팔로우, 차단 | 유저가 한 것과 유저가 당한 것 |
| 알림 | 유저가 받은 것과 유저의 행동으로 다른 유저에게 간 것 |
| 신고 | 유저가 한 것과 유저를 대상으로 한 것 |

## 관리자 API

관리자 웹만 호출합니다. 로블록스 서버와 화면은 쓰지 않습니다. 관리자 웹은 백엔드가 `/admin-web/index.html`로 제공하는 정적 페이지입니다. 요청과 응답 본문은 JSON이고, 돌려줄 값이 없는 성공 응답은 `{}`, 오류 응답은 [백엔드 API와 같은 형식](#오류-응답)입니다.

- 게임용 `X-Server-Secret`으로는 접근할 수 없고, 로그인 세션 쿠키로만 허용합니다. 쿠키는 `HttpOnly`, `Secure`, `SameSite=Strict`이고 8시간 동안 유효합니다.
- `POST /admin/login`을 뺀 모든 요청은 세션이 없거나 만료되었으면 `UNAUTHORIZED`를 보냅니다.
- 계정은 개인별로 발급합니다. 백엔드를 `--create-admin=<loginId>`로 실행해 만듭니다.

| API | 요청 | 응답 `200` |
|---|---|---|
| `POST /admin/login` | `{ "loginId", "password" }` | `{}` |
| `POST /admin/logout` | 없음 | `{}` |
| `GET /admin/users/{handle}` | 없음 | `{ "userId", "username", "handle", "status" }` |
| `PATCH /admin/users/{id}` | `{ "status": "SUSPENDED" }` | `{ "userId", "username", "handle", "status" }` |
| `POST /admin/topics` | `{ "topicDate": "2026-12-24", "title" }` | `{ "id", "topicDate", "title" }` |
| `PATCH /admin/posts/{id}` | `{ "hidden": false }` | `{}` |
| `DELETE /admin/posts/{id}` | 없음 | `{}` |
| `PATCH /admin/comments/{id}` | `{ "hidden": false }` | `{}` |
| `DELETE /admin/comments/{id}` | 없음 | `{}` |
| `GET /admin/reports` | 쿼리 `status=OPEN`, `cursor`, `limit`(기본 20) | 아래 신고 목록 |
| `PATCH /admin/reports/{id}` | `{ "status": "ACCEPTED" }` | `{}` |

- 로그인 정보가 틀리면 `INVALID_CREDENTIALS`를 보냅니다. 같은 IP에서 15분 안에 5번 틀리면 그 IP의 로그인 요청에 15분 동안 `LOGIN_LOCKED`를 보냅니다. 없는 아이디도 똑같이 세고, 로그인에 성공하면 횟수를 지웁니다.
- `GET /admin/users/{handle}`의 `{handle}`에는 핸들이나 로블록스 이름 전체를 대소문자 구분 없이 넣습니다. 핸들이 같은 유저를 먼저 보내고, 없으면 로블록스 이름이 같은 유저를 보냅니다. 로블록스 이름이 같은 유저가 여럿이면 가장 최근에 만든 유저를 보냅니다.
- 유저의 `status`는 `ACTIVE` 또는 `SUSPENDED`입니다.
- `topicDate`는 UTC 날짜입니다. 이미 주제가 있는 날짜이면 `TOPIC_EXISTS`를 보냅니다.
- 주제 `title`은 앞뒤 공백을 지운 뒤 1~100자입니다. 벗어나면 `INVALID_REQUEST`를 보냅니다.
- `{ "hidden": false }`는 숨김을 해제합니다.
- 댓글을 삭제하면 게시물의 `comment_count`를 맞춥니다.
- 대상이 없으면 `NOT_FOUND`를 보냅니다.

### 신고 형식 (잠정)

신고 관련 형식은 신고 담당자(#42)와 확정하기 전까지 바뀔 수 있습니다.

```json
{
  "reports": [{
    "id": 9, "reporterId": 123, "targetType": "POST", "targetId": 101, "reason": "...",
    "status": "OPEN", "createdAt": 1766448000, "targetText": "오늘은 초록", "targetHidden": true, "targetDeleted": false
  }],
  "nextCursor": null
}
```

- `targetType`: `POST`, `COMMENT`, `USER`
- `reason`: 값은 [신고 API의 `reason`](#신고와-알림)과 같습니다.
- `status`: `OPEN`, `ACCEPTED`, `DISMISSED`. `PATCH`로는 `ACCEPTED`와 `DISMISSED`만 보냅니다.
- `PATCH`는 같은 대상의 열린 신고를 함께 처리합니다. 이미 처리한 신고는 바꾸지 않고 성공으로 응답합니다.
- `DISMISSED`로 처리하면 게시물이나 댓글의 숨김도 함께 해제합니다. 이미 처리한 신고를 다시 보내면 숨김 상태를 바꾸지 않습니다.
- `OPEN`인 신고만 자동 숨김의 누적 수에 셉니다.
- `createdAt`: 초 단위 Unix 시각입니다.
- `targetText`는 신고 대상의 글이고, `targetHidden`은 신고 대상이 숨김 상태인지입니다. 숨김 글과 숨김 댓글의 신고도 보냅니다.
- `targetType`이 `USER`이면 `targetText`는 핸들이고 `targetHidden`은 `false`입니다. 글이 없는 코디이거나 대상이 이미 삭제되었으면 `targetText`는 `null`이고, 삭제 여부는 `targetDeleted`로 구분합니다.
- 목록은 `id`가 큰 순서이고, `cursor`보다 `id`가 작은 신고를 보냅니다. `limit`은 최대 50이고, 넘으면 `INVALID_REQUEST`입니다.
- `nextCursor`가 `null`이면 마지막 페이지입니다.

## 화면과 로블록스 서버

`ReplicatedStorage.Remotes` 폴더의 `RemoteFunction`을 사용합니다. 폴더와 Remote는 로블록스 서버가 시작할 때 만들고, 화면은 `WaitForChild`로 기다립니다.

| 이름 | 보내는 값 | 성공 응답 |
|---|---|---|
| `GetMe` | 없음 | `{ ok = true, handle = "minsu_01", canShareContent = true, canLoadEndlessly = true }` |
| `SetHandle` | `handle: string` | `{ ok = true, handle = "minsu_01" }` |
| `SetBio` | `bio: string` | `{ ok = true, bio = "코디 기록장" }` |
| `GetTopic` | 없음 | `{ ok = true, topic = { id, title } }` |
| `GetFeed` | `{ tab, topicId, cursor }` | `{ ok = true, posts, nextCursor }` |
| `CreatePost` | `{ type, bgPreset, caption, topicId }` | `{ ok = true, post }` |
| `CreatePost` (2차 출시, 추천안) | `{ type = "CAPTURE", imageAssetId, caption, topicId }` | `{ ok = true, post }` |
| `DeletePost` | `postId: number` | `{ ok = true }` |
| `SetLike` | `postId: number, liked: boolean` | `{ ok = true }` |
| `GetComments` | `postId: number, cursor: number?` | `{ ok = true, comments, nextCursor }` |
| `CreateComment` | `postId: number, content: string` | `{ ok = true, comment }` |
| `DeleteComment` | `commentId: number` | `{ ok = true }` |
| `GetProfile` | `handle: string, cursor: number?` | `{ ok = true, profile }` |
| `SetFollow` | `userId: number, following: boolean` | `{ ok = true }` |
| `BlockUser` | `userId: number, blocked: boolean` | `{ ok = true }` |
| `GetBlocks` (아직 구현하지 않음) | `cursor: number?` | `{ ok = true, users, nextCursor }` |
| `SearchUsers` (2차 출시) | `query: string` | `{ ok = true, users }` |
| `GetFollowers` (2차 출시) | `userId: number, cursor: number?` | `{ ok = true, users, nextCursor }` |
| `GetFollowing` (2차 출시) | `userId: number, cursor: number?` | `{ ok = true, users, nextCursor }` |
| `GetDecorations` (2차 출시) | 없음 | `{ ok = true, points, decorations }` |
| `SetBorder` (2차 출시) | `border: string` | `{ ok = true, border = "SILVER" }` |
| `Report` | `{ targetType, targetId, reason }` | `{ ok = true }` |
| `GetNotifications` | `cursor: number?` | `{ ok = true, notifications, nextCursor }` |
| `ReadNotifications` | `lastId: number` | `{ ok = true }` |

실패하면 모든 함수가 아래처럼 응답합니다.

```lua
{ ok = false, code = "HANDLE_TAKEN" }
```

- `GetMe`의 성공 응답에 `handle`이 없고(`nil`) `canShareContent`가 `true`이면 핸들 설정 화면을 보여줍니다.
- `GetMe`는 유저 등록이 끝날 때까지 기다렸다가 응답합니다. 등록에 실패했으면 `SERVER_ERROR`를 보내고, 실패하고 10초가 지난 뒤 화면이 다시 호출하면 등록을 다시 시도합니다. 10초 안에 호출하면 바로 `SERVER_ERROR`를 보냅니다.
- 등록이 끝나지 않은 유저가 `SetHandle`을 호출하면 백엔드를 부르지 않고 `SERVER_ERROR`를 보냅니다.
- `SetHandle`은 타입과 형식(`INVALID_HANDLE`) → 쿨타임(`TEXT_COOLDOWN`) → 필터링(`TEXT_FILTERED`) 순서로 검사한 뒤 백엔드를 호출합니다. 현재 핸들과 같으면 형식 검사 뒤 바로 성공을 보냅니다. 로블록스 서버의 쿨타임 검사는 게시물 작성(#29)과 함께 적용하며, 그 전에는 백엔드만 검사합니다.
- 로블록스 서버는 유저와 Remote마다 요청을 하나씩만 처리하고(`SetLike`는 제외), `SetHandle`은 이전 응답 후 2초가 지나야 다시 처리합니다. 처리 중이거나 너무 빠른 요청에는 필터링과 백엔드 호출 없이 `SERVER_ERROR`를 보냅니다. 단, 등록 중에 온 `GetMe`는 진행 중인 등록 결과를 함께 기다립니다.
- 백엔드의 `null`은 화면에 `nil`로 전달됩니다. 게시물, 댓글, 프로필의 필드는 백엔드와 같고, 게시물에만 보는 유저의 `liked: boolean`을 더합니다.
- 코디 정보는 로블록스 서버가 직접 읽습니다. `SetFollow`의 `userId`는 팔로우할 상대이며, 요청한 유저는 항상 `player.UserId`로 정합니다.
- 로블록스 서버는 `hiddenUserIds`에 있는 유저의 글과 댓글을 빼고 보내며, 그 유저의 프로필은 `NOT_FOUND`로 응답합니다. 그래서 `posts`와 `comments`가 비어 있어도 다음 페이지가 있을 수 있습니다. 화면은 `nextCursor`로만 끝을 판단합니다.
- `SearchUsers`, `GetFollowers`, `GetFollowing`은 같은 요청이 처리 중이면 그 결과를 함께 기다리고, 10초 안의 같은 요청에는 저장해 둔 결과를 보냅니다. 새 요청은 Remote마다 2초에 한 번만 처리하고, 더 빠르면 `SERVER_ERROR`를 보냅니다. 화면은 입력이 멈춘 뒤 검색합니다.
- `GetDecorations`도 `SearchUsers`와 같은 방식으로 저장하고 처리하며, 요청 한도에 가까워지면 늦춥니다. 방금 쓴 글의 점수는 최대 10초 늦게 보일 수 있습니다. 화면은 점수나 해금 상태를 보내지 않습니다.
- `SetLike`의 성공은 저장 완료가 아니라 접수입니다. 로블록스 서버가 5초 단위로 모아 보냅니다.
- `BlockUser`는 `blocked`가 `true`이면 차단, `false`이면 해제입니다. `hiddenUserIds`는 클라이언트에 보내지 않고, 내가 차단한 유저의 목록만 `GetBlocks`로 본인에게 보냅니다. 공유 콘텐츠가 제한된 유저도 차단할 수 있어야 하므로 이름을 `Set`으로 시작하지 않습니다.
- `GetBlocks`는 내 프로필의 차단 목록에서 쓰고, 해제는 `BlockUser`(`blocked = false`)로 합니다. 목록의 유저는 모두 `hiddenUserIds`에 있으므로 `GetFollowing`과 달리 `hiddenUserIds`로 거르지 않습니다.
- 텍스트는 길이(`INVALID_TEXT`) → 쿨타임(`TEXT_COOLDOWN`) → 필터링(`TEXT_FILTERED`) 순서로 검사합니다. 필터링 결과가 원문과 다르면 `###`로 바꿔 저장하지 않고 거부합니다.

### 차단, 신고, 알림, 새 글 배지

- 상대가 `hiddenUserIds`에 있어도 `BlockUser`를 거부하지 않고 백엔드를 호출합니다. 거부하면 해제할 수 없고, 상대가 나를 차단했다는 사실이 드러납니다.
- 응답의 `hiddenUserIds`에 상대가 있으면 같은 게임 서버에 있는 두 유저의 저장 목록에 서로를 추가하고, 없으면 서로를 뺍니다. 상대가 다른 서버에 있으면 상대의 목록은 다음 접속 때 갱신됩니다.
- 화면은 차단에 성공하면 이미 불러온 상대의 글과 댓글을 지웁니다.
- `canShareContent`가 `false`인 유저도 `BlockUser`, `Report`, `GetNotifications`, `ReadNotifications`를 쓸 수 있습니다.
- 요청 한도에 가까워지면 `GetNotifications`, 새 글 확인, 읽지 않은 알림 확인은 늦추고, `BlockUser`와 `Report`는 늦추지 않고 보냅니다.

새 글과 읽지 않은 알림은 `Remotes` 폴더의 `RemoteEvent`로 로블록스 서버가 화면에 알립니다.

| 이름 | 화면이 받는 값 |
|---|---|
| `NewPosts` | `latestId: number` |
| `UnreadNotifications` | `hasUnread: boolean` |

- 로블록스 서버는 접속 인원과 관계없이 25초마다 한 번 `GET /api/posts/latest-id?tab=ALL`을 호출하고, `latestId`가 이전보다 커졌을 때만 모든 화면에 보냅니다. 시작한 뒤 첫 결과는 기준으로만 씁니다.
- 보내기 전에 저장해 둔 전체 피드의 첫 페이지를 지웁니다. 그래야 새로고침에 새 글이 바로 나옵니다.
- 화면은 이미 가진 글보다 `latestId`가 크면 전체 탭에만 `새 게시물` 배지를 보여주고, 누르면 배지를 지우고 새로고침합니다.
- 새 글을 확인한 뒤 접속한 유저를 모아 `POST /api/notifications/unread`를 한 번 호출하고, 유저마다 읽지 않은 알림이 있는지를 보냅니다. 실패하면 보내지 않습니다. 등록된 유저가 없으면 호출하지 않습니다.
- 화면은 `hasUnread`가 `true`이면 알림 버튼에 빨간 점을 보여주고, `false`이거나 알림을 열면 지웁니다.

### 정책 제한

`PolicyService`의 값으로 정하며, 확인에 실패하면 둘 다 `false`로 처리합니다.

- `canShareContent`(`IsContentSharingAllowed`)가 `false`이면 읽기만 할 수 있습니다. 핸들 설정 없이 피드를 보여주고, 이름이 `Create`, `Set`으로 시작하는 Remote는 `CONTENT_SHARING_NOT_ALLOWED`를 보냅니다. 이미 쓴 글과 댓글의 삭제는 허용합니다.
- `canLoadEndlessly`(`IsEndlessContentLoadAllowed`)가 `false`이면 화면은 자동으로 이어 불러오지 않고 "더 보기" 버튼을 보여줍니다.

## 오류 코드

| 코드 | 뜻 | 백엔드 상태 코드 | 화면에 전달 |
|---|---|---|---|
| `INVALID_HANDLE` | 핸들 형식 오류 | 400 | O |
| `HANDLE_TAKEN` | 이미 사용 중인 핸들 | 409 | O |
| `HANDLE_CHANGE_LIMIT` | 30일 안에 다시 변경 | 429 | O |
| `TEXT_COOLDOWN` | 60초 안에 다시 작성. 글 없는 코디는 발행하고 10초 안에 다시 발행(로블록스 서버가 판단) | 429 | O |
| `TEXT_FILTERED` | 필터링 결과가 원문과 다름 | 없음, 로블록스 서버가 판단 | O |
| `INVALID_TEXT` | 글이 비었거나 길이 제한을 넘음 | 400 | O |
| `NOT_FOUND` | 대상이 없거나 권한이 없음 | 404 | O |
| `ACCOUNT_SUSPENDED` | 정지된 유저의 작성, 팔로우, 프로필 수정 | 403 | O |
| `DECORATION_LOCKED` (2차 출시) | 점수가 모자라 아직 쓸 수 없는 꾸미기 | 403 | O |
| `CONTENT_SHARING_NOT_ALLOWED` | 공유 콘텐츠가 제한된 유저 | 없음, 로블록스 서버가 판단 | O |
| `ALREADY_REPORTED` | 이미 신고한 대상 | 409 | O |
| `INVALID_REQUEST` | 그 밖의 잘못된 값, 없는 경로(404), 틀린 메서드(405), 지원하지 않는 `Accept`(406)와 `Content-Type`(415) | 400, 404, 405, 406, 415 | X, `SERVER_ERROR`로 바꿔 전달 |
| `USER_NOT_FOUND` | 등록되지 않은 유저의 요청 | 404 | X, `SERVER_ERROR`로 바꿔 전달 |
| `UNAUTHORIZED` | 비밀키가 없거나 틀림, 관리자 세션이 없거나 만료됨, 웹훅 서명이 없거나 틀리거나 시간이 지남 | 401 | X, `SERVER_ERROR`로 바꿔 전달 |
| `INVALID_CREDENTIALS` | 관리자 로그인 정보가 틀림 | 401 | X, 관리자 웹에만 전달 |
| `LOGIN_LOCKED` | 같은 IP에서 관리자 로그인을 5번 틀려 그 IP가 15분 동안 잠김 | 429 | X, 관리자 웹에만 전달 |
| `TOPIC_EXISTS` | 이미 주제가 있는 날짜 | 409 | X, 관리자 웹에만 전달 |
| `SERVER_ERROR` | 백엔드 장애, 응답 없음, 필터링 호출 실패, 등록 전 요청, 너무 빠른 요청 | 500 | O |

표에 없는 상태 코드나 `code`를 받으면 로블록스 서버는 `SERVER_ERROR`로 처리합니다.
