local Errors = require("../src/client/Errors")
local Handle = require("../src/client/Handle")

local tests = {}

tests["핸들이 없고 공유할 수 있으면 설정이 필요하다"] = function()
	assert(Handle.needsSetup(nil, true) == true)
end

tests["핸들이 없고 공유가 제한되면 설정을 건너뛴다"] = function()
	assert(Handle.needsSetup(nil, false) == false)
end

tests["핸들이 있으면 공유 여부와 관계없이 설정을 건너뛴다"] = function()
	assert(Handle.needsSetup("minsu_01", true) == false)
	assert(Handle.needsSetup("minsu_01", false) == false)
end

tests["공유 제한과 정지는 다른 화면과 같은 문구로 알린다"] = function()
	for _, code in { "CONTENT_SHARING_NOT_ALLOWED", "ACCOUNT_SUSPENDED" } do
		assert(Handle.messageFor(code) == Errors.messageFor(code), code)
		assert(Handle.messageFor(code) ~= Handle.messageFor("SERVER_ERROR"), code)
	end
end

tests["모르는 오류는 아이디 저장 실패 문구로 알린다"] = function()
	assert(Handle.messageFor("UNKNOWN") == "저장하지 못했어요. 잠시 뒤에 다시 시도해 주세요.")
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
