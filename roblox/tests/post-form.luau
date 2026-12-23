local Errors = require("../src/client/Errors")
local PostForm = require("../src/client/PostForm")

local function expectCode(code, ...)
	local payload, actual = PostForm.build(...)
	assert(payload == nil and actual == code, `{code}: {actual}`)
end

local tests = {}

tests["텍스트 카드는 고른 배경과 앞뒤 공백을 둔 캡션을 담는다"] = function()
	local payload, code = PostForm.build("TEXT_CARD", "MINT", " 오늘은 초록 ", 7)
	assert(payload and code == nil)
	assert(payload.type == "TEXT_CARD" and payload.bgPreset == "MINT")
	assert(payload.caption == " 오늘은 초록 " and payload.topicId == 7)
end

tests["공백뿐인 텍스트 카드는 거부한다"] = function()
	expectCode("INVALID_TEXT", "TEXT_CARD", "MINT", "", nil)
	expectCode("INVALID_TEXT", "TEXT_CARD", "MINT", " \n\t", nil)
end

tests["한글 150자는 통과하고 151자는 거부한다"] = function()
	local longest = string.rep("가", 150)
	local payload = PostForm.build("TEXT_CARD", "MINT", longest, nil)
	assert(payload and payload.caption == longest)
	expectCode("INVALID_TEXT", "TEXT_CARD", "MINT", longest .. "가", nil)
	expectCode("INVALID_TEXT", "OUTFIT", nil, longest .. "가", nil)
end

tests["캡션 없는 코디는 캡션과 배경을 보내지 않는다"] = function()
	local payload, code = PostForm.build("OUTFIT", "MINT", "  ", nil)
	assert(payload and code == nil and payload.type == "OUTFIT")
	assert(payload.caption == nil and payload.bgPreset == nil)
end

tests["배경을 고르지 않은 텍스트 카드는 전용 문구로 거부한다"] = function()
	expectCode("PRESET_REQUIRED", "TEXT_CARD", nil, "오늘은 초록", nil)
	assert(Errors.messageFor("PRESET_REQUIRED") ~= Errors.messageFor("SERVER_ERROR"))
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
