--!strict

local MESSAGES: { [string]: string } = {
	TEXT_COOLDOWN = "조금 전에 저장했어요. 잠시 뒤에 다시 시도해 주세요.",
	TEXT_FILTERED = "사용할 수 없는 표현이 들어 있어요. 내용을 바꿔 주세요.",
	INVALID_TEXT = "글이 비어 있거나 너무 길어요. 글자 수를 확인해 주세요.",
	INVALID_BIO = "소개글은 줄바꿈 없이 80자까지 쓸 수 있어요.",
	PRESET_REQUIRED = "배경색을 골라 주세요.",
	DECORATION_LOCKED = "점수가 모자라 아직 쓸 수 없어요.",
	ALREADY_REPORTED = "이미 신고한 대상이에요.",
	NOT_FOUND = "대상을 찾을 수 없어요.",
	ACCOUNT_SUSPENDED = "정지된 계정은 이 기능을 사용할 수 없어요.",
	CONTENT_SHARING_NOT_ALLOWED = "이 계정은 콘텐츠를 공유할 수 없어요.",
	SERVER_ERROR = "요청을 처리하지 못했어요. 잠시 뒤에 다시 시도해 주세요.",
}

local Errors = {}

function Errors.messageFor(code: string): string
	return MESSAGES[code] or MESSAGES.SERVER_ERROR
end

return Errors
