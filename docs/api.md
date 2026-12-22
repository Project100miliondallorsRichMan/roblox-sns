# 데이터 형식

화면, 로블록스 서버, 백엔드가 주고받는 형식입니다. 바꿀 때는 양쪽 담당자가 모두 확인합니다.

현재 범위는 1단계의 유저 등록과 핸들 설정입니다.

## 백엔드 API

로블록스 서버만 호출합니다. 요청과 응답 본문은 JSON입니다.

### 공통 헤더

| 헤더 | 값 |
|---|---|
| `Content-Type` | `application/json` |
| `X-Server-Secret` | Secrets Store에서 읽은 비밀키 |
| `X-Roblox-User-Id` | 서버가 `player.UserId`로 채운 값을 문자열로 보냄. 클라이언트가 보낸 값은 쓰지 않음 |

유저 ID는 32비트 범위를 넘으므로 백엔드는 `long`과 `BIGINT`를 사용합니다.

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

핸들을 처음 정하거나 바꿉니다. 핸들 형식은 `^[a-z0-9_.]{3,20}$`입니다.

요청

```json
{ "handle": "minsu_01" }
```

응답 `200`

```json
{ "handle": "minsu_01" }
```

- 최초 설정에는 30일 제한과 60초 쿨타임을 적용하지 않고, `handle_changed_at`과 `last_text_submitted_at`도 기록하지 않습니다.
- 현재 핸들과 같은 값을 보내면 아무것도 바꾸지 않고 `200`을 보냅니다.
- 오류가 겹치면 `INVALID_HANDLE` → `USER_NOT_FOUND` → `HANDLE_CHANGE_LIMIT` → `TEXT_COOLDOWN` → `HANDLE_TAKEN` 순서로 먼저 해당하는 하나만 보냅니다.

## 화면과 로블록스 서버

`ReplicatedStorage.Remotes` 폴더의 `RemoteFunction`을 사용합니다. 폴더와 Remote는 로블록스 서버가 시작할 때 만들고, 화면은 `WaitForChild`로 기다립니다.

| 이름 | 보내는 값 | 성공 응답 |
|---|---|---|
| `GetMe` | 없음 | `{ ok = true, handle = "minsu_01" }` |
| `SetHandle` | `handle: string` | `{ ok = true, handle = "minsu_01" }` |

실패하면 두 함수 모두 아래처럼 응답합니다.

```lua
{ ok = false, code = "HANDLE_TAKEN" }
```

- `GetMe`의 성공 응답에 `handle`이 없으면(`nil`) 핸들 설정 화면을 보여줍니다.
- `GetMe`는 유저 등록이 끝날 때까지 기다렸다가 응답합니다. 등록에 실패했으면 `SERVER_ERROR`를 보내고, 실패하고 10초가 지난 뒤 화면이 다시 호출하면 등록을 다시 시도합니다. 10초 안에 호출하면 바로 `SERVER_ERROR`를 보냅니다.
- 등록이 끝나지 않은 유저가 `SetHandle`을 호출하면 백엔드를 부르지 않고 `SERVER_ERROR`를 보냅니다.
- `SetHandle`은 타입과 형식(`INVALID_HANDLE`) → 쿨타임(`TEXT_COOLDOWN`) → 필터링(`TEXT_FILTERED`) 순서로 검사한 뒤 백엔드를 호출합니다. 현재 핸들과 같으면 형식 검사 뒤 바로 성공을 보냅니다. 로블록스 서버의 쿨타임 검사는 게시물 작성(#29)과 함께 적용하며, 그 전에는 백엔드만 검사합니다.
- 로블록스 서버는 유저마다 요청을 하나씩만 처리하고, `SetHandle`은 이전 응답 후 2초가 지나야 다시 처리합니다. 처리 중이거나 너무 빠른 요청에는 필터링과 백엔드 호출 없이 `SERVER_ERROR`를 보냅니다. 단, 등록 중에 온 `GetMe`는 진행 중인 등록 결과를 함께 기다립니다.

## 오류 코드

| 코드 | 뜻 | 백엔드 상태 코드 | 화면에 전달 |
|---|---|---|---|
| `INVALID_HANDLE` | 핸들 형식 오류 | 400 | O |
| `HANDLE_TAKEN` | 이미 사용 중인 핸들 | 409 | O |
| `HANDLE_CHANGE_LIMIT` | 30일 안에 다시 변경 | 429 | O |
| `TEXT_COOLDOWN` | 60초 안에 다시 작성 | 429 | O |
| `TEXT_FILTERED` | 필터링 결과가 원문과 다름 | 없음, 로블록스 서버가 판단 | O |
| `USER_NOT_FOUND` | 등록되지 않은 유저의 프로필 수정 | 404 | X, `SERVER_ERROR`로 바꿔 전달 |
| `UNAUTHORIZED` | 비밀키가 없거나 틀림 | 401 | X, `SERVER_ERROR`로 바꿔 전달 |
| `SERVER_ERROR` | 백엔드 장애, 응답 없음, 필터링 호출 실패, 등록 전 요청, 너무 빠른 요청 | 500 | O |

표에 없는 상태 코드나 `code`를 받으면 로블록스 서버는 `SERVER_ERROR`로 처리합니다.
