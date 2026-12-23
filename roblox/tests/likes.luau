local Likes = require("../src/server/Likes")

local function setup()
	local state = {
		requests = {},
		waits = 0,
		unregistered = {},
		respond = function()
			return { ok = true, data = {} }
		end,
		onWait = function() end,
	}
	state.likes = Likes.new({
		get = function(userId)
			return if state.unregistered[userId] then nil else { hiddenUserIds = {} }
		end,
		request = function(method, path, userId, body)
			assert(method == "POST" and path == "/api/likes/batch" and userId == 0)
			table.insert(state.requests, body.likes)
			return state.respond()
		end,
		wait = function()
			state.waits += 1
			state.onWait()
		end,
	})
	return state
end

local function set(state, userId, postId, liked)
	return state.likes:set({ UserId = userId }, postId, liked)
end

local function expectLikes(sent, expected)
	local actual = {}
	for _, like in sent do
		local key = `{like.userId}:{like.postId}`
		assert(actual[key] == nil, `{key} 중복`)
		actual[key] = like.liked
	end
	for key, liked in expected do
		assert(actual[key] == liked, `{key}: {actual[key]}`)
	end
	for key in actual do
		assert(expected[key] ~= nil, key)
	end
end

local function fail()
	return { ok = false, code = "SERVER_ERROR" }
end

local function succeed()
	return { ok = true, data = {} }
end

local function startPausedFlush(state, respond)
	state.respond = function()
		coroutine.yield()
		return respond()
	end
	local thread = coroutine.create(function()
		state.likes:flush()
	end)
	assert(coroutine.resume(thread))
	return thread
end

local tests = {}

tests["여러 유저와 글을 한 번에 보내고 같은 글은 마지막 상태만 보낸다"] = function()
	local state = setup()
	assert(state.likes:flush() and #state.requests == 0)
	assert(set(state, 7, 101, true).ok)
	assert(set(state, 7, 101, false).ok)
	assert(set(state, 7, 102, true).ok)
	assert(set(state, 8, 101, true).ok)
	assert(#state.requests == 0)
	assert(state.likes:flush() and #state.requests == 1)
	expectLikes(state.requests[1], { ["7:101"] = false, ["7:102"] = true, ["8:101"] = true })
	assert(state.likes:flush() and #state.requests == 1)
end

tests["실패하거나 오류가 나면 다음 전송에 다시 보낸다"] = function()
	for _, respond in {
		fail,
		function()
			error("연결 실패")
		end,
	} do
		local state = setup()
		state.respond = respond
		set(state, 7, 101, true)
		assert(not state.likes:flush())
		state.respond = succeed
		assert(state.likes:flush() and #state.requests == 2)
		expectLikes(state.requests[2], { ["7:101"] = true })
	end
end

tests["전송 중에 바뀐 상태를 덮어쓰지 않고 동시에 보내지 않는다"] = function()
	for _, case in {
		{ respond = fail, expected = { ["7:101"] = false, ["7:102"] = true } },
		{ respond = succeed, expected = { ["7:101"] = false } },
	} do
		local state = setup()
		set(state, 7, 101, true)
		set(state, 7, 102, true)
		local thread = startPausedFlush(state, case.respond)
		set(state, 7, 101, false)
		assert(not state.likes:flush() and #state.requests == 1)
		assert(coroutine.resume(thread))
		state.respond = succeed
		assert(state.likes:flush() and #state.requests == 2)
		expectLikes(state.requests[2], case.expected)
	end
end

tests["1001개는 1000개와 1개로 나눠 보낸다"] = function()
	local state = setup()
	for index = 0, 1000 do
		assert(set(state, index // 100 + 1, index % 100 + 1, true).ok)
	end
	assert(state.likes:flush() and #state.requests == 2)
	assert(#state.requests[1] == 1000 and #state.requests[2] == 1)
end

tests["한 유저의 101번째 글은 거부하고 이미 있는 글의 변경은 받는다"] = function()
	local state = setup()
	for postId = 1, 100 do
		assert(set(state, 7, postId, true).ok)
	end
	local result = set(state, 7, 101, true)
	assert(not result.ok and result.code == "SERVER_ERROR")
	assert(set(state, 7, 100, false).ok and set(state, 8, 101, true).ok)
	assert(state.likes:flush() and #state.requests[1] == 101)
	assert(set(state, 7, 101, true).ok)
end

tests["종료할 때 진행 중 전송을 기다리고 남은 항목을 보낸다"] = function()
	local state = setup()
	set(state, 7, 101, true)
	local thread = startPausedFlush(state, succeed)
	set(state, 7, 102, true)
	state.onWait = function()
		assert(#state.requests == 1)
		state.respond = succeed
		assert(coroutine.resume(thread))
	end
	state.likes:close()
	assert(state.waits == 1 and #state.requests == 2)
	expectLikes(state.requests[2], { ["7:102"] = true })
end

tests["종료할 때 실패하면 3번까지만 보낸다"] = function()
	local state = setup()
	state.likes:close()
	assert(#state.requests == 0)
	state.respond = fail
	set(state, 7, 101, true)
	state.likes:close()
	assert(#state.requests == 3)
end

tests["잘못된 값과 등록 안 된 유저는 접수하지 않는다"] = function()
	local state = setup()
	state.unregistered[9] = true
	for _, case in {
		{ 7, "101", true },
		{ 7, 0, true },
		{ 7, 1.5, true },
		{ 7, 0 / 0, true },
		{ 7, nil, true },
		{ 7, 101, nil },
		{ 7, 101, 1 },
		{ 9, 101, true },
	} do
		local result = set(state, case[1], case[2], case[3])
		assert(not result.ok and result.code == "SERVER_ERROR")
	end
	assert(state.likes:flush() and #state.requests == 0)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
