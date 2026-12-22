local BackendTarget = require("../src/server/BackendTarget")

local LOCAL_URL = "http://localhost:8080"
local AWS_URL = "https://roblox-sns-dev.duckdns.org"

local tests = {}

tests["Studio에 비밀키가 있으면 로컬 백엔드를 쓴다"] = function()
	assert(BackendTarget.choose(true, true) == LOCAL_URL)
end

tests["Studio에 비밀키가 없으면 주소가 없다"] = function()
	assert(BackendTarget.choose(true, false) == nil)
end

tests["실제 게임에 비밀키가 있으면 AWS를 쓴다"] = function()
	assert(BackendTarget.choose(false, true) == AWS_URL)
end

tests["실제 게임에 비밀키가 없어도 AWS를 쓴다"] = function()
	assert(BackendTarget.choose(false, false) == AWS_URL)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
