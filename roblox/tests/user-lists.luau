local UserLists = require("../src/server/UserLists")

local PLAYER = { UserId = 7 }
local OTHER_PLAYER = { UserId = 8 }
local TARGET_ID = 123
local INVALID_IDS = { 0 / 0, math.huge, 1.5, 0, -1, 2 ^ 53 + 2, "123", {}, true, false }

local function setup()
	local state = {
		now = 100,
		requests = {},
		sessions = { [7] = { hiddenUserIds = {} }, [8] = { hiddenUserIds = {} } },
	}
	state.respond = function(request)
		return {
			ok = true,
			data = {
				users = { { userId = 50, handle = "first" }, { userId = request.userId + 1000, handle = "own" } },
				nextCursor = 40,
			},
		}
	end
	state.lists = UserLists.new({
		get = function(userId)
			return state.sessions[userId]
		end,
		request = function(method, path, userId, body, canWait)
			local request = { method = method, path = path, userId = userId, body = body, canWait = canWait }
			table.insert(state.requests, request)
			return state.respond(request)
		end,
		now = function()
			return state.now
		end,
		wait = function()
			coroutine.yield()
		end,
	})
	return state
end

local function expectCode(result, code)
	assert(not result.ok and result.data == nil and result.code == code, `{code} 대신 {result.code}`)
end

local function expectUsers(result, ids)
	assert(result.ok, result.code)
	assert(#result.data.users == #ids, `유저 {#result.data.users}명`)
	for index, id in ids do
		assert(result.data.users[index].userId == id, `{index}번째 유저 {result.data.users[index].userId}`)
	end
end

local function start(action)
	local running = {}
	running.thread = coroutine.create(function()
		running.result = action()
	end)
	assert(coroutine.resume(running.thread))
	return running
end

local function pauseRequests(state)
	local respond = state.respond
	state.respond = function(request)
		coroutine.yield()
		return respond(request)
	end
end

local function search(state, player, query)
	return state.lists:search(player or PLAYER, query or "min")
end

local tests = {}

tests["같은 검색은 응답 후 10초 동안 백엔드를 한 번만 부른다"] = function()
	local state = setup()
	expectUsers(search(state), { 50, 1007 })
	state.now = 109.9
	expectUsers(search(state), { 50, 1007 })
	expectUsers(search(state, PLAYER, "@MIN"), { 50, 1007 })
	assert(#state.requests == 1)
	state.now = 110
	expectUsers(search(state), { 50, 1007 })
	assert(#state.requests == 2)
end

tests["처리 중인 같은 요청은 같은 결과를 함께 기다린다"] = function()
	for _, failure in { false, true } do
		local state = setup()
		if failure then
			state.respond = function()
				return { ok = false, code = "NOT_FOUND" }
			end
		end
		pauseRequests(state)
		local function followers()
			return state.lists:followers(PLAYER, TARGET_ID)
		end
		local first, second = start(followers), start(followers)
		assert(first.result == nil and second.result == nil)
		assert(coroutine.resume(first.thread))
		assert(coroutine.resume(second.thread))
		assert(#state.requests == 1)
		for _, running in { first, second } do
			if failure then
				expectCode(running.result, "NOT_FOUND")
			else
				expectUsers(running.result, { 50, 1007 })
			end
		end
	end
end

tests["캐시한 뒤 숨긴 유저는 빠지고 숨김을 풀면 다시 나온다"] = function()
	local state = setup()
	expectUsers(search(state), { 50, 1007 })
	state.sessions[7].hiddenUserIds = { 50 }
	expectUsers(search(state), { 1007 })
	state.sessions[7].hiddenUserIds = {}
	expectUsers(search(state), { 50, 1007 })
	assert(#state.requests == 1)
end

tests["숨긴 유저의 목록은 백엔드를 부르지 않고 조회 중에 숨겨도 NOT_FOUND다"] = function()
	local state = setup()
	pauseRequests(state)
	local running = start(function()
		return state.lists:followers(PLAYER, TARGET_ID)
	end)
	state.sessions[7].hiddenUserIds = { TARGET_ID }
	assert(coroutine.resume(running.thread))
	expectCode(running.result, "NOT_FOUND")
	state.now = 105
	expectCode(state.lists:followers(PLAYER, TARGET_ID), "NOT_FOUND")
	expectCode(state.lists:following(PLAYER, TARGET_ID), "NOT_FOUND")
	assert(#state.requests == 1)
end

tests["형식이 틀린 검색은 백엔드를 부르지 않고 빈 결과를 준다"] = function()
	local state = setup()
	for _, query in { "%", "../x", string.rep("a", 21), "", "@", "@@min", "a&limit=50", "abc\n", 123, {}, false } do
		expectUsers(state.lists:search(PLAYER, query), {})
	end
	expectUsers(state.lists:search(PLAYER, nil), {})
	assert(#state.requests == 0)
	expectUsers(search(state, PLAYER, "@" .. string.rep("A", 20)), { 50, 1007 })
	assert(state.requests[1].path == "/api/users?query=" .. string.rep("a", 20))
end

tests["형식이 틀린 userId와 cursor, 등록 전 요청은 SERVER_ERROR다"] = function()
	local state = setup()
	for _, id in INVALID_IDS do
		expectCode(state.lists:followers(PLAYER, id), "SERVER_ERROR")
		expectCode(state.lists:following(PLAYER, TARGET_ID, id), "SERVER_ERROR")
	end
	expectCode(state.lists:followers(PLAYER, nil), "SERVER_ERROR")
	state.sessions[7] = nil
	expectCode(search(state), "SERVER_ERROR")
	assert(#state.requests == 0 and next(state.lists.viewers) == nil)
end

tests["목록과 cursor마다 따로 조회하고 nextCursor를 전달한다"] = function()
	local state = setup()
	local calls = {
		{ "followers", nil, "/api/users/123/followers" },
		{ "followers", 40, "/api/users/123/followers?cursor=40" },
		{ "following", nil, "/api/users/123/following" },
		{ "following", 2 ^ 53, "/api/users/123/following?cursor=9007199254740992" },
	}
	for index, call in calls do
		local result = state.lists[call[1]](state.lists, PLAYER, TARGET_ID, call[2])
		assert(result.ok and result.data.nextCursor == 40)
		local request = state.requests[index]
		assert(request.method == "GET" and request.path == call[3], request.path)
		assert(request.userId == 7 and request.body == nil and request.canWait == true)
		state.now += 2
	end
end

tests["두 유저의 캐시와 조회 제한은 섞이지 않는다"] = function()
	local state = setup()
	expectUsers(search(state, PLAYER), { 50, 1007 })
	expectUsers(search(state, OTHER_PLAYER), { 50, 1008 })
	expectUsers(search(state, PLAYER), { 50, 1007 })
	assert(#state.requests == 2)
end

tests["실패와 예외는 캐시하지 않는다"] = function()
	local state = setup()
	local respond = state.respond
	state.respond = function()
		return { ok = false, code = "NOT_FOUND" }
	end
	expectCode(search(state), "NOT_FOUND")
	state.now = 102
	state.respond = function()
		error("연결 끊김")
	end
	expectCode(search(state), "SERVER_ERROR")
	state.now = 104
	state.respond = respond
	expectUsers(search(state), { 50, 1007 })
	assert(#state.requests == 3)
end

tests["검색 직후 팔로워 목록은 허용하고 2초 안의 다른 검색은 거부한다"] = function()
	local state = setup()
	assert(search(state).ok)
	assert(state.lists:followers(PLAYER, TARGET_ID).ok)
	assert(state.lists:following(PLAYER, TARGET_ID).ok and #state.requests == 3)
	state.now = 101.9
	expectCode(search(state, PLAYER, "other"), "SERVER_ERROR")
	expectCode(state.lists:followers(PLAYER, TARGET_ID, 40), "SERVER_ERROR")
	expectCode(state.lists:following(PLAYER, TARGET_ID, 40), "SERVER_ERROR")
	assert(search(state).ok and #state.requests == 3)
	state.now = 102
	assert(search(state, PLAYER, "other").ok and #state.requests == 4)
end

tests["만료된 항목은 새 조회 때 지운다"] = function()
	local state = setup()
	for index = 1, 30 do
		assert(search(state, PLAYER, `user{index}`).ok)
		state.now += 2
	end
	local count = 0
	for _ in state.lists.viewers[7].entries do
		count += 1
	end
	assert(count == 5, `{count}개`)
end

tests["나가면 캐시를 지우고 늦게 온 응답도 남기지 않는다"] = function()
	local state = setup()
	assert(search(state).ok)
	state.lists:remove(7)
	expectUsers(search(state), { 50, 1007 })
	assert(#state.requests == 2)
	state.now = 105
	pauseRequests(state)
	local running = start(function()
		return state.lists:followers(PLAYER, TARGET_ID)
	end)
	state.sessions[7] = nil
	state.lists:remove(7)
	assert(coroutine.resume(running.thread))
	expectCode(running.result, "SERVER_ERROR")
	assert(next(state.lists.viewers) == nil)
end

tests["꾸미기 목록은 응답을 그대로 주고 10초 동안 백엔드를 한 번만 부른다"] = function()
	local state = setup()
	local decorations = { { type = "BORDER", name = "SILVER", requiredPoints = 100 } }
	state.respond = function()
		return { ok = true, data = { points = 51, decorations = decorations } }
	end
	for _, now in { 100, 109.9 } do
		state.now = now
		local result = state.lists:decorations(PLAYER)
		assert(result.ok and result.data.points == 51 and result.data.decorations == decorations)
	end
	assert(#state.requests == 1)
	local request = state.requests[1]
	assert(request.method == "GET" and request.path == "/api/users/me/decorations")
	assert(request.userId == 7 and request.body == nil and request.canWait == true)
	state.now = 110
	assert(state.lists:decorations(PLAYER).ok and #state.requests == 2)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
