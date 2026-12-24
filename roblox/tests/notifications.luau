local Notifications = require("../src/server/Notifications")

local PLAYER = { UserId = 7 }
local PAGE = { notifications = { { id = 88, type = "FOLLOW", actorId = 123, read = false } }, nextCursor = 88 }

local function setup()
	local state = { requests = {}, sessions = { [7] = {} } }
	state.notifications = Notifications.new({
		get = function(userId)
			return state.sessions[userId]
		end,
		request = function(method, path, userId, body, canWait)
			local request = { method = method, path = path, userId = userId, body = body, canWait = canWait }
			table.insert(state.requests, request)
			if state.pauses then
				coroutine.yield()
			end
			if state.fails then
				return { ok = false, code = "SERVER_ERROR" }
			end
			if path == "/api/notifications/unread" then
				return { ok = true, data = { userIds = { 8 } } }
			end
			return { ok = true, data = if method == "GET" then PAGE else {} }
		end,
	})
	return state
end

local function start(action)
	local running = {}
	running.thread = coroutine.create(function()
		running.result = action()
	end)
	assert(coroutine.resume(running.thread))
	return running
end

local function expectError(result)
	assert(not result.ok and result.data == nil and result.code == "SERVER_ERROR", result.code)
end

local tests = {}

tests["조회는 늦출 수 있는 요청으로, 읽음 처리는 늦추지 않는 요청으로 요청한 유저의 것만 보낸다"] = function()
	local state = setup()
	local first = state.notifications:list(PLAYER, nil)
	assert(first.ok and first.data.notifications[1].id == 88 and first.data.nextCursor == 88)
	assert(state.notifications:list(PLAYER, 88).ok)
	assert(state.notifications:markRead(PLAYER, 88).ok)

	for index, path in { "/api/notifications", "/api/notifications?cursor=88" } do
		local request = state.requests[index]
		assert(request.method == "GET" and request.path == path and request.userId == 7, request.path)
		assert(request.body == nil and request.canWait == true)
	end
	local read = state.requests[3]
	assert(read.method == "POST" and read.path == "/api/notifications/read" and read.userId == 7)
	assert(read.body.lastId == 88 and not read.canWait)
end

tests["잘못된 값과 등록되지 않은 유저의 요청은 보내지 않는다"] = function()
	local state = setup()
	for _, value in { 0 / 0, math.huge, 1.5, 0, -1, 2 ^ 53 + 2, "88", {}, true } :: { any } do
		expectError(state.notifications:list(PLAYER, value))
		expectError(state.notifications:markRead(PLAYER, value))
	end
	expectError(state.notifications:markRead(PLAYER, nil))
	expectError(state.notifications:list({ UserId = 9 }, nil))
	expectError(state.notifications:markRead({ UserId = 9 }, 88))
	assert(#state.requests == 0)
end

tests["같은 요청이 처리 중이면 거절하고 조회와 읽음 처리는 서로 막지 않는다"] = function()
	local state = setup()
	state.pauses = true
	local listing = start(function()
		return state.notifications:list(PLAYER, nil)
	end)
	local marking = start(function()
		return state.notifications:markRead(PLAYER, 88)
	end)
	expectError(state.notifications:list(PLAYER, nil))
	expectError(state.notifications:markRead(PLAYER, 88))
	assert(#state.requests == 2)

	state.pauses = false
	assert(coroutine.resume(listing.thread) and listing.result.ok)
	assert(coroutine.resume(marking.thread) and marking.result.ok)
	assert(state.notifications:list(PLAYER, nil).ok and state.notifications:markRead(PLAYER, 88).ok)

	state.pauses = true
	for _, action in { state.notifications.list, state.notifications.markRead } do
		start(function()
			return action(state.notifications, PLAYER, 88)
		end)
	end
	state.notifications:remove(PLAYER.UserId)
	state.pauses = false
	assert(state.notifications:list(PLAYER, nil).ok and state.notifications:markRead(PLAYER, 88).ok)
end

tests["등록된 유저만 모아 한 번에 묻고 유저마다 읽지 않은 알림이 있는지 알려 준다"] = function()
	local state = setup()
	state.sessions[8] = {}
	local hasUnread = state.notifications:checkUnread({ 7, 8, 9 })
	assert(hasUnread[7] == false and hasUnread[8] == true and hasUnread[9] == nil)

	assert(#state.requests == 1)
	local request = state.requests[1]
	assert(request.method == "POST" and request.path == "/api/notifications/unread" and request.userId == 0)
	assert(table.concat(request.body.userIds, " ") == "7 8" and request.canWait == true)
end

tests["등록된 유저가 없으면 묻지 않고 요청이 실패하면 아무것도 알리지 않는다"] = function()
	local state = setup()
	assert(state.notifications:checkUnread({}) == nil and state.notifications:checkUnread({ 9 }) == nil)
	assert(#state.requests == 0)
	state.fails = true
	assert(state.notifications:checkUnread({ 7 }) == nil and #state.requests == 1)
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
