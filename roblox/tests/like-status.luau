local LikeStatus = require("../src/server/LikeStatus")

local function setup()
	local state = { now = 100, requests = {}, sentAt = {}, liked = {} }
	state.respond = function(items)
		local liked = {}
		for _, item in items do
			if state.liked[`{item.userId}:{item.postId}`] then
				table.insert(liked, item)
			end
		end
		return { ok = true, data = { liked = liked } }
	end
	state.status = LikeStatus.new({
		request = function(method, path, userId, body, canWait)
			assert(method == "POST" and path == "/api/likes/status" and userId == 0 and canWait == true)
			table.insert(state.requests, body.items)
			table.insert(state.sentAt, state.now)
			return state.respond(body.items)
		end,
		now = function()
			return state.now
		end,
		wait = function(seconds)
			coroutine.yield(seconds)
		end,
	})
	return state
end

local function start(state, userId, postIds)
	local running = { postIds = postIds }
	local posts = {}
	for _, id in postIds do
		table.insert(posts, { id = id })
	end
	running.thread = coroutine.create(function()
		running.liked = state.status:find(userId, posts)
	end)
	assert(coroutine.resume(running.thread))
	return running
end

local function advance(state, seconds, runnings)
	state.now += seconds
	for _, running in runnings do
		if coroutine.status(running.thread) ~= "dead" then
			assert(coroutine.resume(running.thread))
		end
	end
end

local function expectLiked(running, expected)
	assert(coroutine.status(running.thread) == "dead", "아직 기다리는 중")
	for index, liked in expected do
		local actual = running.liked[running.postIds[index]] == true
		assert(actual == liked, `{index}번째 글 {actual}`)
	end
end

local tests = {}

tests["여러 유저의 요청을 한 번에 보내고 각자 자기 결과만 받는다"] = function()
	local state = setup()
	state.liked["7:101"] = true
	state.liked["8:102"] = true
	local first = start(state, 7, { 101, 102 })
	local second = start(state, 8, { 101, 102 })
	assert(#state.requests == 0)
	advance(state, 0.1, { first, second })
	assert(#state.requests == 1 and #state.requests[1] == 4)
	expectLiked(first, { true, false })
	expectLiked(second, { false, true })
end

tests["다음 조회는 1초 간격을 지킨다"] = function()
	local state = setup()
	local first = start(state, 7, { 101 })
	advance(state, 0.125, { first })
	expectLiked(first, { false })
	local second = start(state, 7, { 101 })
	advance(state, 0.5, { second })
	assert(#state.requests == 1 and coroutine.status(second.thread) == "suspended")
	advance(state, 0.5, { second })
	expectLiked(second, { false })
	assert(#state.requests == 2 and state.sentAt[2] - state.sentAt[1] >= 1)
end

tests["조회가 실패하거나 오류가 나도 모두 풀려나고 다음 조회는 된다"] = function()
	for _, respond in
		{
			function()
				return { ok = false, code = "SERVER_ERROR" }
			end,
			function()
				error("연결 끊김")
			end,
		}
	do
		local state = setup()
		state.liked["7:101"] = true
		local succeed = state.respond
		state.respond = respond
		local first = start(state, 7, { 101 })
		local second = start(state, 8, { 101 })
		advance(state, 0.1, { first, second })
		expectLiked(first, { false })
		expectLiked(second, { false })
		state.respond = succeed
		local third = start(state, 7, { 101 })
		advance(state, 1, { third })
		expectLiked(third, { true })
	end
end

tests["한 번에 1000개를 넘으면 나눠 보낸다"] = function()
	local state = setup()
	local runnings = {}
	for userId = 1, 101 do
		local postIds = {}
		for postId = 1, 10 do
			table.insert(postIds, postId)
		end
		table.insert(runnings, start(state, userId, postIds))
	end
	state.liked["101:10"] = true
	advance(state, 0.1, runnings)
	assert(#state.requests == 1 and #state.requests[1] == 1000)
	advance(state, 1, runnings)
	assert(#state.requests == 2 and #state.requests[2] == 10)
	assert(runnings[101].liked[10])
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
