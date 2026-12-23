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

for name, test in tests do
	test()
	print("통과: " .. name)
end
