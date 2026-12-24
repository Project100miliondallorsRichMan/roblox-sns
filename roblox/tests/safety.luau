local Safety = require("../src/server/Safety")

local PLAYER = { UserId = 7 }
local OTHER_PLAYER = { UserId = 8 }
local REPORT = { targetType = "POST", targetId = 101, reason = "SPAM" }
local INVALID_IDS = { 0 / 0, math.huge, -math.huge, 1.5, 0, -1, 2 ^ 53 + 2, "123", {}, true }

local function setup()
	local state = {
		requests = {},
		sessions = { [7] = { hiddenUserIds = { 50 } }, [8] = { hiddenUserIds = { 60 } } },
		respond = function(request)
			if request.path == "/api/reports" then
				return { ok = true, data = {} }
			end
			local targetId = tonumber(string.match(request.path, "%d+"))
			return { ok = true, data = { hiddenUserIds = if request.method == "PUT" then { targetId } else {} } }
		end,
	}
	state.safety = Safety.new({
		get = function(userId)
			return state.sessions[userId]
		end,
		request = function(method, path, userId, body, canWait)
			local request = { method = method, path = path, userId = userId, body = body, canWait = canWait }
			table.insert(state.requests, request)
			return state.respond(request)
		end,
	})
	return state
end

local function expectCode(result, code)
	assert(not result.ok and result.data == nil and result.code == code, `{code} 대신 {result.code}`)
end

local function expectHidden(state, userId, expected)
	local actual = table.concat(state.sessions[userId].hiddenUserIds, ",")
	assert(actual == expected, `{userId}: {expected} 대신 {actual}`)
end

local function startPaused(state, action)
	local respond = state.respond
	state.respond = function(request)
		coroutine.yield()
		return respond(request)
	end
	local request = {}
	request.thread = coroutine.create(function()
		request.result = action()
	end)
	assert(coroutine.resume(request.thread))
	state.respond = respond
	return request
end

local tests = {}

tests["차단하면 같은 서버의 두 유저 목록에 서로 들어가고 해제하면 서로 빠진다"] = function()
	local state = setup()
	assert(state.safety:block(PLAYER, 8, true).ok)
	expectHidden(state, 7, "50,8")
	expectHidden(state, 8, "60,7")
	assert(state.safety:block(PLAYER, 8, false).ok)
	expectHidden(state, 7, "50")
	expectHidden(state, 8, "60")
	local block, unblock = state.requests[1], state.requests[2]
	assert(block.method == "PUT" and block.path == "/api/users/8/block" and block.userId == 7)
	assert(unblock.method == "DELETE" and unblock.path == "/api/users/8/block" and unblock.userId == 7)
end

tests["상대가 다른 서버에 있으면 내 목록만 바뀐다"] = function()
	local state = setup()
	assert(state.safety:block(PLAYER, 2 ^ 53, true).ok)
	assert(state.requests[1].path == "/api/users/9007199254740992/block")
	assert(#state.sessions[7].hiddenUserIds == 2 and state.sessions[7].hiddenUserIds[2] == 2 ^ 53)
	expectHidden(state, 8, "60")
	assert(state.safety:block(PLAYER, 2 ^ 53, false).ok)
	expectHidden(state, 7, "50")
end

tests["해제해도 응답에 상대가 남아 있으면 유지하고 두 번 차단해도 중복되지 않는다"] = function()
	local state = setup()
	assert(state.safety:block(PLAYER, 8, true).ok)
	assert(state.safety:block(PLAYER, 8, true).ok)
	state.respond = function()
		return { ok = true, data = { hiddenUserIds = { 8 } } }
	end
	assert(state.safety:block(PLAYER, 8, false).ok)
	assert(#state.requests == 3)
	expectHidden(state, 7, "50,8")
	expectHidden(state, 8, "60,7")
end

tests["응답을 기다리는 동안 다시 접속한 유저는 새 목록에 반영한다"] = function()
	local state = setup()
	local paused = startPaused(state, function()
		return state.safety:block(PLAYER, 8, true)
	end)
	state.sessions[7] = { hiddenUserIds = {} }
	state.sessions[8] = nil
	assert(coroutine.resume(paused.thread) and paused.result.ok)
	expectHidden(state, 7, "8")
end

tests["잘못된 값과 등록이 안 된 유저는 백엔드를 부르지 않는다"] = function()
	local state = setup()
	local function expectReportRejected(key, value)
		local report = table.clone(REPORT)
		report[key] = value
		expectCode(state.safety:report(PLAYER, report), "SERVER_ERROR")
	end
	for _, id in INVALID_IDS do
		expectCode(state.safety:block(PLAYER, id, true), "SERVER_ERROR")
		expectReportRejected("targetId", id)
	end
	expectCode(state.safety:block(PLAYER, nil, true), "SERVER_ERROR")
	for _, blocked in { "true", 1, {} } do
		expectCode(state.safety:block(PLAYER, 8, blocked), "SERVER_ERROR")
	end
	expectCode(state.safety:block(PLAYER, 8, nil), "SERVER_ERROR")
	for _, value in { "SEXUAL", "spam", 1, {}, 0 / 0 } do
		expectReportRejected("targetType", value)
		expectReportRejected("reason", value)
	end
	for _, key in { "targetType", "targetId", "reason" } do
		expectReportRejected(key, nil)
	end
	for _, value in { "POST", 1, true } do
		expectCode(state.safety:report(PLAYER, value), "SERVER_ERROR")
	end
	expectCode(state.safety:report(PLAYER, nil), "SERVER_ERROR")
	state.sessions[7] = nil
	expectCode(state.safety:block(PLAYER, 8, true), "SERVER_ERROR")
	expectCode(state.safety:report(PLAYER, REPORT), "SERVER_ERROR")
	assert(#state.requests == 0)
end

tests["차단 목록은 숨길 유저여도 거르지 않고 조회할 때마다 백엔드를 부른다"] = function()
	local state = setup()
	local users = { { userId = 50, handle = "minsu_01" } }
	state.respond = function()
		return { ok = true, data = { users = users, nextCursor = 31 } }
	end
	local first = state.safety:list(PLAYER)
	assert(first.ok and first.data.nextCursor == 31)
	assert(#first.data.users == 1 and first.data.users[1].userId == 50)
	users = {}
	local second = state.safety:list(PLAYER)
	assert(second.ok and #second.data.users == 0)
	assert(#state.requests == 2)
	for _, request in state.requests do
		assert(request.method == "GET" and request.path == "/api/users/me/blocks" and request.userId == 7)
		assert(request.body == nil and request.canWait == true)
	end
end

tests["차단 목록은 올바른 cursor만 경로에 붙이고 등록이 안 된 유저는 거부한다"] = function()
	local state = setup()
	assert(state.safety:list(PLAYER, 2 ^ 53).ok)
	assert(state.requests[1].path == "/api/users/me/blocks?cursor=9007199254740992")
	for _, cursor in INVALID_IDS do
		expectCode(state.safety:list(PLAYER, cursor), "SERVER_ERROR")
	end
	state.sessions[7] = nil
	expectCode(state.safety:list(PLAYER), "SERVER_ERROR")
	assert(#state.requests == 1)
end

tests["차단 목록은 유저마다 하나씩만 조회한다"] = function()
	local state = setup()
	local paused = startPaused(state, function()
		return state.safety:list(PLAYER)
	end)
	expectCode(state.safety:list(PLAYER), "SERVER_ERROR")
	assert(state.safety:list(OTHER_PLAYER).ok)
	assert(#state.requests == 2)
	assert(coroutine.resume(paused.thread) and paused.result.ok)
	assert(state.safety:list(PLAYER).ok)
end

tests["신고는 정해진 대상과 이유를 받아 필요한 세 값만 보낸다"] = function()
	local state = setup()
	for _, targetType in { "POST", "COMMENT", "USER" } do
		for _, reason in { "INAPPROPRIATE", "HARASSMENT", "SPAM", "PERSONAL_INFO", "OTHER" } do
			local value = { targetType = targetType, targetId = 101, reason = reason, memo = "직접 쓴 글" }
			assert(state.safety:report(PLAYER, value).ok)
			local request = state.requests[#state.requests]
			assert(request.method == "POST" and request.path == "/api/reports" and request.userId == 7)
			assert(request.body.targetType == targetType and request.body.targetId == 101)
			assert(request.body.reason == reason and request.body.memo == nil)
		end
	end
end

tests["실패하면 목록을 그대로 두고 code를 전달한다"] = function()
	local state = setup()
	for _, code in { "NOT_FOUND", "SERVER_ERROR", "ALREADY_REPORTED" } do
		state.respond = function()
			return { ok = false, code = code }
		end
		expectCode(state.safety:block(PLAYER, 8, true), code)
		expectCode(state.safety:block(PLAYER, 50, false), code)
		expectCode(state.safety:report(PLAYER, REPORT), code)
	end
	expectHidden(state, 7, "50")
	expectHidden(state, 8, "60")
end

tests["기다리지 않는 요청으로 보내고 유저마다 종류별로 하나씩만 처리한다"] = function()
	local state = setup()
	local actions = {
		function(player)
			return state.safety:block(player, 123, true)
		end,
		function(player)
			return state.safety:report(player, REPORT)
		end,
	}
	local paused = {}
	for _, action in actions do
		table.insert(paused, startPaused(state, function()
			return action(PLAYER)
		end))
		expectCode(action(PLAYER), "SERVER_ERROR")
		assert(action(OTHER_PLAYER).ok)
	end
	assert(#state.requests == 4)
	for _, request in state.requests do
		assert(not request.canWait)
	end
	for index, request in paused do
		assert(coroutine.resume(request.thread) and request.result.ok)
		assert(actions[index](PLAYER).ok)
	end
end

tests["나간 유저의 처리 중 상태를 지운다"] = function()
	local state = setup()
	for _, action in {
		function()
			return state.safety:block(PLAYER, 8, true)
		end,
		function()
			return state.safety:list(PLAYER)
		end,
		function()
			return state.safety:report(PLAYER, REPORT)
		end,
	} do
		startPaused(state, action)
		state.safety:remove(PLAYER.UserId)
		assert(action().ok)
	end
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
