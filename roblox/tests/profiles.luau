local Profiles = require("../src/server/Profiles")
local TextSubmission = require("../src/server/TextSubmission")

local PLAYER = { UserId = 7 }

local function setup()
	local state = {
		filterCalls = 0,
		requests = {},
		session = { hiddenUserIds = {} },
	}
	local submission = TextSubmission.new({
		filter = function(text)
			state.filterCalls += 1
			return text
		end,
		now = function()
			return 100
		end,
	})
	state.profiles = Profiles.new({
		get = function()
			return state.session
		end,
		submitText = function(...)
			return submission:submit(...)
		end,
		request = function(method, path, userId, body)
			table.insert(state.requests, { method = method, path = path, userId = userId, body = body })
			return { ok = true, data = { bio = body.bio } }
		end,
	})
	return state
end

local function expectCode(result, code)
	assert(not result.ok and result.data == nil and result.code == code, `{code} 대신 {result.code}`)
end

local tests = {}

tests["빈 소개글은 필터링 없이 저장하고 쿨타임을 시작한다"] = function()
	local state = setup()
	local result = state.profiles:setBio(PLAYER, "")
	assert(result.ok and state.filterCalls == 0)
	local request = state.requests[1]
	assert(request.method == "PATCH" and request.path == "/api/users/me/profile")
	assert(request.userId == PLAYER.UserId and request.body.bio == "")
	expectCode(state.profiles:setBio(PLAYER, "코디 기록장"), "TEXT_COOLDOWN")
	assert(#state.requests == 1)
end

tests["소개글은 줄바꿈 없이 80자까지만 받는다"] = function()
	local state = setup()
	for _, bio in { "첫 줄\n둘째 줄", "첫 줄\r둘째 줄", "\n", string.rep("가", 81), 123, {} } do
		expectCode(state.profiles:setBio(PLAYER, bio), "INVALID_TEXT")
	end
	expectCode(state.profiles:setBio(PLAYER, nil), "INVALID_TEXT")
	assert(state.filterCalls == 0 and #state.requests == 0)
	local bio = string.rep("가", 80)
	assert(state.profiles:setBio(PLAYER, bio).data.bio == bio)
	assert(state.filterCalls == 1)
end

tests["등록이 안 된 유저는 백엔드를 부르지 않는다"] = function()
	local state = setup()
	state.session = nil
	expectCode(state.profiles:setBio(PLAYER, "소개"), "SERVER_ERROR")
	assert(#state.requests == 0)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
