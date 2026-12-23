local Comments = require("../src/server/Comments")
local Posts = require("../src/server/Posts")
local TextSubmission = require("../src/server/TextSubmission")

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
		filter = function(text)
			return text
		end,
	}
	state.respond = function(method)
		if method == "GET" then
			return { ok = true, data = { comments = state.stored, nextCursor = 54 } }
		end
		return { ok = true, data = { id = 56 } }
	end
	local function get(userId)
		return state.sessions[userId]
	end
	local function now()
		return state.now
	end
	local submission = TextSubmission.new({
		filter = function(text)
			return state.filter(text)
		end,
		now = now,
	})
	local function submitText(...)
		return submission:submit(...)
	end
	local function request(method, path, userId, body, canWait)
		assert((canWait == true) == (method == "GET"))
		table.insert(state.requests, { name = `{method} {path}`, userId = userId, body = body })
		return state.respond(method)
	end
	state.comments = Comments.new({
		get = get,
		submitText = submitText,
		request = request,
		now = now,
		wait = function(seconds)
			if state.pausesOnWait then
				coroutine.yield()
			else
				state.now += seconds
			end
		end,
	})
	state.posts = Posts.new({
		get = get,
		readOutfit = function()
			return {}
		end,
		submitText = submitText,
		request = request,
		now = now,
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
	state.respond = function(method)
		local response = respond(method)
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
	assert(state.requests[1].userId == 0)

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

tests["댓글은 게시물과 쿨타임을 함께 쓰고 검사를 통과한 글만 저장한다"] = function()
	local state = setup()
	expectCode(state.comments:create(PLAYER, 101, string.rep("가", 101)), "INVALID_TEXT")
	expectCode(state.comments:create(PLAYER, 101, " "), "INVALID_TEXT")
	expectCode(state.comments:create(PLAYER, 101, nil), "INVALID_TEXT")
	local filter = state.filter
	state.filter = function()
		error("필터링 장애")
	end
	expectCode(state.comments:create(PLAYER, 101, "예뻐요"), "SERVER_ERROR")
	state.filter = function()
		return "###"
	end
	expectCode(state.comments:create(PLAYER, 101, "예뻐요"), "TEXT_FILTERED")
	assert(#state.requests == 0)

	state.filter = filter
	assert(state.posts:create(PLAYER, { type = "TEXT_CARD", bgPreset = "MINT", caption = "오늘은 초록" }).ok)
	expectCode(state.comments:create(PLAYER, 101, "예뻐요"), "TEXT_COOLDOWN")
	assert(#state.requests == 1)
	state.now = 160
	local content = string.rep("가", 100)
	local result = state.comments:create(PLAYER, 101, content)
	assert(result.ok and result.data.id == 56)
	local request = state.requests[2]
	assert(request.name == `POST {LIST_PATH}` and request.userId == 7 and request.body.content == content)
end

tests["작성이나 삭제에 성공하면 먼저 시작된 조회의 옛 결과를 다시 쓰지 않는다"] = function()
	for name, change in
		{
			["POST /api/posts/101/comments"] = function(state)
				return state.comments:create(PLAYER, 101, "예뻐요")
			end,
			["DELETE /api/comments/55"] = function(state)
				return state.comments:delete(PLAYER, 55)
			end,
		}
	do
		local state = setup()
		state.comments:list(OTHER_PLAYER, 101, 54)
		local old = startPaused(state, function()
			return state.comments:list(PLAYER, 101)
		end)
		local changing = startPaused(state, function()
			return change(state)
		end)
		expectCode(change(state), "SERVER_ERROR")
		assert(coroutine.resume(changing.thread))
		assert(changing.result.ok and #state.requests == 3 and state.requests[3].name == name)

		state.stored = { { id = 56, authorId = 7 } }
		assert(coroutine.resume(old.thread))
		expectComments(old.result, { 55, 54 })
		expectComments(state.comments:list(PLAYER, 101), { 56 })
		expectComments(state.comments:list(OTHER_PLAYER, 101, 54), { 56 })
		assert(#state.requests == 5)
	end
end

tests["작성은 그 글만 비우고 실패한 작성과 삭제는 저장된 댓글을 남긴다"] = function()
	local state = setup()
	state.comments:list(PLAYER, 10)
	state.comments:list(OTHER_PLAYER, 101)
	local succeed = state.respond
	state.respond = function()
		return { ok = false, code = "NOT_FOUND" }
	end
	expectCode(state.comments:create(PLAYER, 10, "예뻐요"), "NOT_FOUND")
	expectCode(state.comments:delete(PLAYER, 55), "NOT_FOUND")
	state.respond = succeed
	state.comments:list(PLAYER, 10)
	assert(#state.requests == 4)
	assert(state.comments:create(PLAYER, 10, "예뻐요").ok)
	state.comments:list(OTHER_PLAYER, 101)
	assert(#state.requests == 5)
	state.comments:list(PLAYER, 10)
	assert(#state.requests == 6)
end

tests["잘못된 값, 등록 전 유저, 핸들 없는 유저의 작성은 백엔드를 부르지 않는다"] = function()
	local state = setup()
	for _, id in { 0, 1.5, "101", {}, -1, 0 / 0 } :: { any } do
		expectCode(state.comments:list(PLAYER, id), "SERVER_ERROR")
		expectCode(state.comments:list(PLAYER, 101, id), "SERVER_ERROR")
		expectCode(state.comments:create(PLAYER, id, "예뻐요"), "SERVER_ERROR")
		expectCode(state.comments:delete(PLAYER, id), "SERVER_ERROR")
	end
	expectCode(state.comments:list(PLAYER, nil), "SERVER_ERROR")
	expectCode(state.comments:create(PLAYER, nil, "예뻐요"), "SERVER_ERROR")
	expectCode(state.comments:delete(PLAYER, nil), "SERVER_ERROR")

	local unregistered = { UserId = 9 }
	expectCode(state.comments:list(unregistered, 101), "SERVER_ERROR")
	expectCode(state.comments:create(unregistered, 101, "예뻐요"), "SERVER_ERROR")
	expectCode(state.comments:delete(unregistered, 55), "SERVER_ERROR")
	state.sessions[7].handle = nil
	expectCode(state.comments:create(PLAYER, 101, "예뻐요"), "SERVER_ERROR")
	assert(#state.requests == 0)
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
