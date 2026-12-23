local TextSubmission = require("../src/server/TextSubmission")

local PLAYER = { UserId = 7 }
local OTHER_PLAYER = { UserId = 8 }
local MAX_LENGTH = 5

local function passThrough(text)
	return text
end

local function setup()
	local state = {
		time = 100,
		filterCalls = 0,
		saved = {},
		filter = passThrough,
	}
	state.save = function(text)
		table.insert(state.saved, text)
		return { ok = true, data = { caption = text } }
	end
	state.submission = TextSubmission.new({
		filter = function(text, userId)
			assert(userId == PLAYER.UserId or userId == OTHER_PLAYER.UserId)
			state.filterCalls += 1
			return state.filter(text)
		end,
		now = function()
			return state.time
		end,
	})
	return state
end

local function submit(state, player, text)
	return state.submission:submit(player, text, MAX_LENGTH, state.save)
end

local function expectCode(state, text, code)
	local result = submit(state, PLAYER, text)
	assert(not result.ok and result.code == code, `{text}: {result.code}`)
end

local function startPaused(state, player, text)
	state.filter = function(value)
		coroutine.yield()
		return value
	end
	local request = {}
	request.thread = coroutine.create(function()
		request.result = submit(state, player, text)
	end)
	assert(coroutine.resume(request.thread))
	state.filter = passThrough
	return request
end

local tests = {}

tests["저장하면 60초 동안 다음 글을 막는다"] = function()
	local state = setup()
	local result = submit(state, PLAYER, "첫 글")
	assert(result.ok and result.data.caption == "첫 글")
	expectCode(state, "다음 글", "TEXT_COOLDOWN")
	state.time += 59
	expectCode(state, "다음 글", "TEXT_COOLDOWN")
	assert(state.filterCalls == 1 and #state.saved == 1)
	state.time += 1
	assert(submit(state, PLAYER, "다음 글").ok)
	assert(state.saved[2] == "다음 글")
end

tests["형식이 틀리면 필터링을 부르지 않는다"] = function()
	local state = setup()
	for _, text in { 123, "", "   ", " \n\t", "\255", "가\255", string.rep("가", MAX_LENGTH + 1) } do
		expectCode(state, text, "INVALID_TEXT")
	end
	expectCode(state, nil, "INVALID_TEXT")
	assert(state.filterCalls == 0 and #state.saved == 0)
	assert(submit(state, PLAYER, string.rep("가", MAX_LENGTH)).ok)
	expectCode(state, "", "INVALID_TEXT")
end

tests["필터링에 걸리거나 실패하면 저장하지 않고 바로 다시 시도할 수 있다"] = function()
	local state = setup()
	state.filter = function()
		return "####"
	end
	expectCode(state, "글", "TEXT_FILTERED")
	state.filter = function()
		error("필터링 장애")
	end
	expectCode(state, "글", "SERVER_ERROR")
	assert(state.filterCalls == 2 and #state.saved == 0)
	state.filter = passThrough
	assert(submit(state, PLAYER, "글").ok)
end

tests["저장이 실패하거나 오류가 나면 바로 다시 시도할 수 있다"] = function()
	local state = setup()
	local save = state.save
	state.save = function()
		return { ok = false, code = "ACCOUNT_SUSPENDED" }
	end
	expectCode(state, "글", "ACCOUNT_SUSPENDED")
	state.save = function()
		error("저장 장애")
	end
	expectCode(state, "글", "SERVER_ERROR")
	state.save = save
	assert(submit(state, PLAYER, "글").ok)
end

tests["처리 중인 유저의 두 번째 요청만 막는다"] = function()
	local state = setup()
	local request = startPaused(state, PLAYER, "첫 글")
	expectCode(state, "둘째", "SERVER_ERROR")
	assert(state.filterCalls == 1)
	assert(submit(state, OTHER_PLAYER, "다른 글").ok)
	assert(coroutine.resume(request.thread))
	assert(request.result.ok)
	expectCode(state, "둘째", "TEXT_COOLDOWN")
end

tests["처리 중에 나간 유저의 정보는 남지 않는다"] = function()
	local state = setup()
	local request = startPaused(state, PLAYER, "글")
	state.submission:remove(PLAYER.UserId)
	assert(coroutine.resume(request.thread))
	assert(request.result.ok)
	assert(state.submission.pending[PLAYER.UserId] == nil)
	assert(state.submission.allowedAt[PLAYER.UserId] == nil)
end

tests["나갔다 돌아온 유저의 새 요청은 이전 요청이 끝나도 유지된다"] = function()
	local state = setup()
	local before = startPaused(state, PLAYER, "이전")
	state.submission:remove(PLAYER.UserId)
	local after = startPaused(state, PLAYER, "이후")
	assert(coroutine.resume(before.thread))
	expectCode(state, "셋째", "SERVER_ERROR")
	assert(coroutine.resume(after.thread))
	assert(after.result.ok)
	expectCode(state, "셋째", "TEXT_COOLDOWN")
end

tests["빈 글을 허용하면 빈 문자열만 필터링 없이 저장한다"] = function()
	local state = setup()
	local function submitBlank(text)
		return state.submission:submit(PLAYER, text, MAX_LENGTH, state.save, true)
	end
	assert(submitBlank(123).code == "INVALID_TEXT")
	assert(submitBlank(string.rep(" ", MAX_LENGTH + 1)).code == "INVALID_TEXT")
	assert(submitBlank("").ok)
	assert(state.filterCalls == 0 and state.saved[1] == "")
	assert(submitBlank("").code == "TEXT_COOLDOWN")
	state.time += 60
	assert(submitBlank("  ").ok)
	assert(state.filterCalls == 1 and state.saved[2] == "  ")
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
