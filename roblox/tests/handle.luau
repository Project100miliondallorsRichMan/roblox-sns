local Handle = require("../src/server/Handle")
local TextSubmission = require("../src/server/TextSubmission")

local PLAYER = { UserId = 7 }

local function setup()
	local state = {
		time = 100,
		filterCalls = 0,
		saveCalls = 0,
		session = { hiddenUserIds = {} },
		filter = function(text)
			return text
		end,
		saveResult = { ok = true, data = { handle = "minsu_01" } },
	}
	local function filter(text, userId)
		assert(userId == PLAYER.UserId)
		state.filterCalls += 1
		return state.filter(text)
	end
	local function now()
		return state.time
	end
	state.submission = TextSubmission.new({ filter = filter, now = now })
	state.handle = Handle.new({
		get = function()
			return state.session
		end,
		filter = filter,
		submitText = function(...)
			return state.submission:submit(...)
		end,
		save = function(player, value)
			assert(player == PLAYER)
			state.savedValue = value
			state.saveCalls += 1
			return state.saveResult
		end,
		now = now,
	})
	return state
end

local function expectCode(state, value, code)
	local result = state.handle:set(PLAYER, value)
	assert(not result.ok and result.code == code, `{value}: {result.code}`)
end

local tests = {}

tests["형식이 틀리면 필터링을 부르지 않는다"] = function()
	local state = setup()
	for _, value in { 123, "ab", string.rep("a", 21), "Minsu", "민수민수", "abc\n", "a b c" } do
		expectCode(state, value, "INVALID_HANDLE")
	end
	expectCode(state, nil, "INVALID_HANDLE")
	assert(state.filterCalls == 0 and state.saveCalls == 0)
	assert(state.handle:set(PLAYER, "a.1").ok)
	state.time += 2
	assert(state.handle:set(PLAYER, string.rep("a", 20)).ok)
end

tests["필터링에 걸리거나 실패하면 저장하지 않는다"] = function()
	local state = setup()
	state.filter = function()
		return "####"
	end
	expectCode(state, "minsu_01", "TEXT_FILTERED")
	state.time += 2
	state.filter = function()
		error("필터링 장애")
	end
	expectCode(state, "minsu_01", "SERVER_ERROR")
	assert(state.filterCalls == 2 and state.saveCalls == 0)
	assert(state.session.handle == nil)
end

tests["저장하면 보관한 핸들이 바뀌고 같은 값은 바로 성공한다"] = function()
	local state = setup()
	assert(state.handle:set(PLAYER, "minsu_01").data.handle == "minsu_01")
	assert(state.session.handle == "minsu_01" and state.savedValue == "minsu_01")
	assert(state.handle:set(PLAYER, "minsu_01").data.handle == "minsu_01")
	assert(state.filterCalls == 1 and state.saveCalls == 1)
end

tests["겹친 요청과 응답 후 2초 안의 요청은 처리하지 않는다"] = function()
	local state = setup()
	state.filter = function(text)
		coroutine.yield()
		return text
	end
	local first
	local thread = coroutine.create(function()
		first = state.handle:set(PLAYER, "minsu_01")
	end)
	assert(coroutine.resume(thread))
	state.filter = function(text)
		return text
	end
	state.time += 60
	expectCode(state, "minsu_02", "SERVER_ERROR")
	assert(coroutine.resume(thread))
	assert(first.ok)
	state.time += 1.9
	expectCode(state, "minsu_02", "SERVER_ERROR")
	assert(state.filterCalls == 1 and state.saveCalls == 1)
	state.time += 0.1
	assert(state.handle:set(PLAYER, "minsu_02").ok)
end

tests["등록 전에는 저장하지 않고 백엔드 오류는 그대로 전달한다"] = function()
	local state = setup()
	local session = state.session
	state.session = nil
	expectCode(state, "minsu_01", "SERVER_ERROR")
	assert(state.saveCalls == 0)
	state.session = session
	state.saveResult = { ok = false, code = "HANDLE_TAKEN" }
	expectCode(state, "minsu_01", "HANDLE_TAKEN")
	assert(session.handle == nil)
end

tests["처리 중에 나간 유저의 정보는 남지 않는다"] = function()
	local state = setup()
	state.filter = function(text)
		coroutine.yield()
		return text
	end
	local thread = coroutine.create(function()
		state.handle:set(PLAYER, "minsu_01")
	end)
	assert(coroutine.resume(thread))
	state.handle:remove(PLAYER.UserId)
	assert(coroutine.resume(thread))
	assert(state.handle.allowedAt[PLAYER.UserId] == nil)
end

tests["핸들 변경은 글 작성과 60초 쿨타임을 공유한다"] = function()
	local state = setup()
	state.session.handle = "minsu_01"
	local function submitPost()
		return state.submission:submit(PLAYER, "글", 150, function()
			return { ok = true }
		end)
	end
	assert(submitPost().ok)
	expectCode(state, "minsu_02", "TEXT_COOLDOWN")
	assert(state.filterCalls == 1 and state.saveCalls == 0)
	assert(state.session.handle == "minsu_01")
	state.time += 60
	assert(state.handle:set(PLAYER, "minsu_02").ok)
	assert(state.session.handle == "minsu_02" and state.savedValue == "minsu_02")
	assert(submitPost().code == "TEXT_COOLDOWN")
end

tests["최초 설정은 쿨타임을 검사하지도 시작하지도 않는다"] = function()
	local state = setup()
	state.submission.allowedAt[PLAYER.UserId] = state.time + 30
	assert(state.handle:set(PLAYER, "minsu_01").ok)
	state.time += 30
	assert(state.handle:set(PLAYER, "minsu_02").ok)
	state.time += 2
	expectCode(state, "minsu_03", "TEXT_COOLDOWN")
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
