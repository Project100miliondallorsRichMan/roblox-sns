--!strict

local Errors = require("./Errors")

local MIN_LENGTH = 3
local MAX_LENGTH = 20

local MESSAGES: { [string]: string } = {
	INVALID_HANDLE = "영문 소문자, 숫자, 밑줄(_), 마침표(.)만 써서 3~20자로 입력해 주세요.",
	HANDLE_TAKEN = "이미 사용 중인 아이디예요. 다른 아이디를 입력해 주세요.",
	HANDLE_CHANGE_LIMIT = "아이디는 30일에 한 번만 바꿀 수 있어요.",
	TEXT_COOLDOWN = "조금 전에 저장했어요. 60초 뒤에 다시 시도해 주세요.",
	TEXT_FILTERED = "사용할 수 없는 표현이 들어 있어요. 다른 아이디를 입력해 주세요.",
	CONTENT_SHARING_NOT_ALLOWED = Errors.messageFor("CONTENT_SHARING_NOT_ALLOWED"),
	ACCOUNT_SUSPENDED = Errors.messageFor("ACCOUNT_SUSPENDED"),
	SERVER_ERROR = "저장하지 못했어요. 잠시 뒤에 다시 시도해 주세요.",
}

local Handle = {}

function Handle.isValid(handle: string): boolean
	return #handle >= MIN_LENGTH and #handle <= MAX_LENGTH and string.match(handle, "^[a-z0-9_.]+$") ~= nil
end

function Handle.needsSetup(handle: string?, canShareContent: boolean): boolean
	return handle == nil and canShareContent
end

function Handle.messageFor(code: string): string
	return MESSAGES[code] or MESSAGES.SERVER_ERROR
end

return Handle
