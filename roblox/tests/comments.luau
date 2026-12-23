local Comments = require("../src/server/Comments")

local PLAYER = { UserId = 7 }
local OTHER_PLAYER = { UserId = 8 }
local LIST_PATH = "/api/posts/101/comments"

local function setup()
	local state = {
		now = 100,
		requests = {},
		sessions = {
			[7] = { handle = "minsu_01", hiddenUserIds = {} },
			[8] = { handle = "jiwoo", hiddenUserIds = {} },
		},
		stored = { { id = 55, authorId = 50 }, { id = 54, authorId = 60 } },
	}
	state.respond = function()
		return { ok = true, data = { comments = state.stored, nextCursor = 54 } }
	end
	state.comments = Comments.new({
		get = function(userId)
			return state.sessions[userId]
		end,
		request = function(method, path, userId, body, canWait)
			assert(method == "GET" and body == nil and canWait == true)
			table.insert(state.requests, { name = `{method} {path}`, userId = userId })
			return state.respond()
		end,
		now = function()
			return state.now
		end,
		wait = function(seconds)
			if state.pausesOnWait then
				coroutine.yield()
			else
				state.now += seconds
			end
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

local function startPaused(state, action)
	local respond = state.respond
	state.respond = function()
		local response = respond()
		coroutine.yield()
		return response
	end
	local running = start(action)
	state.respond = respond
	return running
end

local function expectComments(result, ids)
	assert(result.ok, result.code)
	assert(result.data.nextCursor == 54, `다음 위치 {result.data.nextCursor}`)
	assert(#result.data.comments == #ids, `댓글 {#result.data.comments}개`)
	for index, id in ids do
		assert(result.data.comments[index].id == id, `{index}번째 댓글 {result.data.comments[index].id}`)
	end
end

local function expectCode(result, code)
	assert(not result.ok and result.code == code, `{code} 대신 {result.code}`)
end

local tests = {}

tests["같은 글의 동시 조회는 한 번만 부르고 5초 동안 함께 쓴다"] = function()
	local state = setup()
	state.pausesOnWait = true
	local first = startPaused(state, function()
		return state.comments:list(PLAYER, 101)
	end)
	local second = start(function()
		return state.comments:list(OTHER_PLAYER, 101)
	end)
	assert(first.result == nil and second.result == nil)
	expectCode(state.comments:list(PLAYER, 101), "SERVER_ERROR")
	assert(coroutine.resume(first.thread))
	assert(coroutine.resume(second.thread))
	expectComments(first.result, { 55, 54 })
	expectComments(second.result, { 55, 54 })
	assert(#state.requests == 1 and state.requests[1].name == `GET {LIST_PATH}`)

	state.now = 104.9
	expectComments(state.comments:list(OTHER_PLAYER, 101), { 55, 54 })
	assert(#state.requests == 1)
	state.now = 105
	expectComments(state.comments:list(OTHER_PLAYER, 101), { 55, 54 })
	assert(#state.requests == 2)
end

tests["차단한 유저의 댓글은 저장된 뒤에도 빠지고 다음 위치와 원본은 그대로다"] = function()
	local state = setup()
	expectComments(state.comments:list(PLAYER, 101), { 55, 54 })
	state.sessions[7] = { handle = "minsu_01", hiddenUserIds = { 50 } }
	expectComments(state.comments:list(PLAYER, 101), { 54 })
	state.sessions[7].hiddenUserIds = { 50, 60 }
	expectComments(state.comments:list(PLAYER, 101), {})
	expectComments(state.comments:list(OTHER_PLAYER, 101), { 55, 54 })
	assert(#state.requests == 1 and #state.stored == 2)
end

tests["새 조회는 유저마다 1초 간격을 두고 실패는 2초만 저장하며 만료된 항목은 지운다"] = function()
	local state = setup()
	state.comments:list(PLAYER, 101)
	state.comments:list(PLAYER, 101)
	state.comments:list(OTHER_PLAYER, 101, 54)
	assert(state.now == 100 and state.requests[2].name == `GET {LIST_PATH}?cursor=54`)
	state.comments:list(PLAYER, 102)
	assert(state.now == 101 and #state.requests == 3)

	state.now = 110
	local succeed = state.respond
	state.respond = function()
		error("연결 끊김")
	end
	expectCode(state.comments:list(PLAYER, 103), "SERVER_ERROR")
	assert(state.comments.entries[LIST_PATH] == nil)
	state.respond = succeed
	state.now = 111.9
	expectCode(state.comments:list(PLAYER, 103), "SERVER_ERROR")
	assert(#state.requests == 4)
	state.now = 112
	expectComments(state.comments:list(PLAYER, 103), { 55, 54 })

	state.pausesOnWait = true
	local waiting = start(function()
		return state.comments:list(PLAYER, 104)
	end)
	state.sessions[7] = nil
	state.comments:remove(7)
	assert(coroutine.resume(waiting.thread))
	expectCode(waiting.result, "SERVER_ERROR")
	assert(#state.requests == 5 and state.comments.allowedAt[7] == nil and state.comments.listing[7] == nil)
end

tests["잘못된 값과 등록 전 유저의 조회는 백엔드를 부르지 않는다"] = function()
	local state = setup()
	for _, id in { 0, 1.5, "101", {}, -1, 0 / 0 } :: { any } do
		expectCode(state.comments:list(PLAYER, id), "SERVER_ERROR")
		expectCode(state.comments:list(PLAYER, 101, id), "SERVER_ERROR")
	end
	expectCode(state.comments:list(PLAYER, nil), "SERVER_ERROR")

	local unregistered = { UserId = 9 }
	expectCode(state.comments:list(unregistered, 101), "SERVER_ERROR")
	assert(#state.requests == 0)
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
