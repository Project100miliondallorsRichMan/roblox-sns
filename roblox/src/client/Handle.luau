--!strict

local MIN_LENGTH = 3
local MAX_LENGTH = 20

local MESSAGES: { [string]: string } = {
	INVALID_HANDLE = "영문 소문자, 숫자, 밑줄(_), 마침표(.)만 써서 3~20자로 입력해 주세요.",
	HANDLE_TAKEN = "이미 사용 중인 핸들이에요. 다른 핸들을 입력해 주세요.",
	HANDLE_CHANGE_LIMIT = "핸들은 30일에 한 번만 바꿀 수 있어요.",
	TEXT_COOLDOWN = "조금 전에 저장했어요. 60초 뒤에 다시 시도해 주세요.",
	TEXT_FILTERED = "사용할 수 없는 표현이 들어 있어요. 다른 핸들을 입력해 주세요.",
	SERVER_ERROR = "저장하지 못했어요. 잠시 뒤에 다시 시도해 주세요.",
}

local Handle = {}

function Handle.isValid(handle: string): boolean
	return #handle >= MIN_LENGTH and #handle <= MAX_LENGTH and string.match(handle, "^[a-z0-9_.]+$") ~= nil
end

function Handle.messageFor(code: string): string
	return MESSAGES[code] or MESSAGES.SERVER_ERROR
end

return Handle
