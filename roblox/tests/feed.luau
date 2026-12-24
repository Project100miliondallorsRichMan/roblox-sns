local Feed = require("../src/server/Feed")

local PLAYER = { UserId = 7 }
local OTHER_PLAYER = { UserId = 8 }
local TOPIC_PATH = "/api/topics/today"

local function setup()
	local state = {
		now = 100,
		paths = {},
		userIds = {},
		sessions = { [7] = { hiddenUserIds = {} }, [8] = { hiddenUserIds = {} } },
	}
	state.respond = function(path, userId)
		if path == TOPIC_PATH then
			return { ok = true, data = { topic = { id = 7, title = "초록색 코디" } } }
		end
		return { ok = true, data = { posts = { { id = 101, authorId = 50 }, { id = 92, authorId = userId } }, nextCursor = 92 } }
	end
	state.feed = Feed.new({
		get = function(userId)
			return state.sessions[userId]
		end,
		request = function(method, path, userId, body, canWait)
			assert(method == "GET" and body == nil and canWait == true)
			table.insert(state.paths, path)
			table.insert(state.userIds, userId)
			return state.respond(path, userId)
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
		markLiked = function(userId, posts)
			for _, post in posts do
				post.liked = userId == 8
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

local function expectPosts(result, ids, liked)
	assert(result.ok, result.code)
	assert(result.data.nextCursor == 92, `다음 위치 {result.data.nextCursor}`)
	assert(#result.data.posts == #ids, `글 {#result.data.posts}개`)
	for index, id in ids do
		assert(result.data.posts[index].id == id, `{index}번째 글 {result.data.posts[index].id}`)
		assert(result.data.posts[index].liked == (liked == true))
	end
end

local function expectError(result)
	assert(not result.ok and result.data == nil and result.code == "SERVER_ERROR", result.code)
end

local tests = {}

tests["전체 피드와 주제는 모든 유저가 25초 동안 한 번의 조회를 함께 쓴다"] = function()
	for _, load in
		{
			function(state, player)
				return state.feed:page(player, { tab = "ALL" })
			end,
			function(state, player)
				return state.feed:topic(player)
			end,
		}
	do
		local state = setup()
		state.pausesOnWait = true
		local respond = state.respond
		state.respond = function(path, userId)
			coroutine.yield()
			return respond(path, userId)
		end
		local first = start(function()
			return load(state, PLAYER)
		end)
		local second = start(function()
			return load(state, OTHER_PLAYER)
		end)
		assert(first.result == nil and second.result == nil)
		expectError(load(state, OTHER_PLAYER))
		assert(coroutine.resume(first.thread))
		assert(coroutine.resume(second.thread))
		assert(first.result.ok and second.result.ok and #state.paths == 1)

		state.respond = respond
		state.now = 124.9
		assert(load(state, OTHER_PLAYER).ok and #state.paths == 1)
		state.now = 125
		assert(load(state, OTHER_PLAYER).ok and #state.paths == 2)
	end
end

tests["차단한 유저의 글만 빼고 다음 위치와 다른 유저의 결과는 그대로 둔다"] = function()
	local state = setup()
	state.sessions[7].hiddenUserIds = { 50 }
	expectPosts(state.feed:page(PLAYER, { tab = "ALL" }), { 92 })
	expectPosts(state.feed:page(OTHER_PLAYER, { tab = "ALL" }), { 101, 92 }, true)
	state.sessions[7].hiddenUserIds = { 50, 0, 7 }
	expectPosts(state.feed:page(PLAYER, { tab = "ALL" }), {})
	expectPosts(state.feed:page(PLAYER, { tab = "FOLLOWING" }), {})
	assert(#state.paths == 2)
end

tests["조회하는 동안 바뀐 차단 목록을 쓰고 함께 쓰는 글은 고치지 않는다"] = function()
	local state = setup()
	local shared = { { id = 101, authorId = 50 }, { id = 92, authorId = 60 } }
	state.respond = function()
		state.sessions[7] = { hiddenUserIds = { 50 } }
		return { ok = true, data = { posts = shared, nextCursor = 92 } }
	end
	expectPosts(state.feed:page(PLAYER, { tab = "ALL" }), { 92 })
	assert(#shared == 2 and shared[1].liked == nil and shared[2].liked == nil)

	state.now = 125
	state.feed:page(PLAYER, { tab = "ALL", cursor = 92 })
	assert(state.feed.entries["/api/posts?tab=ALL"] == nil)
end

tests["팔로잉 피드는 유저마다 새로 조회하고 주제와 커서는 따로 저장한다"] = function()
	local state = setup()
	for _, player in { PLAYER, OTHER_PLAYER } do
		local result = state.feed:page(player, { tab = "FOLLOWING", topicId = 7 })
		assert(result.data.posts[2].authorId == player.UserId)
	end
	state.feed:page(PLAYER, { tab = "FOLLOWING", cursor = 92 })
	state.feed:page(PLAYER, { tab = "ALL" })
	state.feed:page(PLAYER, { tab = "ALL", cursor = 92 })
	state.feed:page(PLAYER, { tab = "ALL", topicId = 7, cursor = 5000000000 })
	local expected = {
		"/api/posts?tab=FOLLOWING",
		"/api/posts?tab=FOLLOWING",
		"/api/posts?tab=FOLLOWING&cursor=92",
		"/api/posts?tab=ALL",
		"/api/posts?tab=ALL&cursor=92",
		"/api/posts?tab=ALL&topicId=7&cursor=5000000000",
	}
	assert(table.concat(state.paths, "\n") == table.concat(expected, "\n"), table.concat(state.paths, "\n"))
end

tests["함께 쓰는 조회는 userId 0으로, 팔로잉 피드는 유저의 userId로 보낸다"] = function()
	local state = setup()
	state.feed:page(PLAYER, { tab = "ALL" })
	state.feed:topic(PLAYER)
	state.feed:page(PLAYER, { tab = "FOLLOWING" })
	assert(table.concat(state.userIds, ",") == "0,0,7", table.concat(state.userIds, ","))
end

tests["새 조회는 유저마다 2초 간격을 지키고 실패는 2초 동안 함께 쓴다"] = function()
	local state = setup()
	state.feed:page(PLAYER, { tab = "ALL" })
	state.feed:page(PLAYER, { tab = "ALL" })
	assert(state.now == 100)
	state.feed:page(OTHER_PLAYER, { tab = "ALL", cursor = 92 })
	assert(state.now == 100)
	state.feed:page(PLAYER, { tab = "ALL", cursor = 80 })
	assert(state.now == 102)
	state.feed:page(PLAYER, { tab = "FOLLOWING" })
	assert(state.now == 104 and #state.paths == 4)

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
		local failing = setup()
		local succeed = failing.respond
		failing.respond = respond
		expectError(failing.feed:page(PLAYER, { tab = "ALL" }))
		expectError(failing.feed:page(OTHER_PLAYER, { tab = "ALL" }))
		assert(#failing.paths == 1)
		failing.respond = succeed
		failing.now = 102
		expectPosts(failing.feed:page(OTHER_PLAYER, { tab = "ALL" }), { 101, 92 }, true)
	end
end

tests["잘못된 값, 등록 전 유저, 처리 중인 유저, 나간 유저는 조회하지 않는다"] = function()
	local state = setup()
	for _, value in
		{
			"ALL",
			{},
			{ tab = "TOPIC" },
			{ tab = "ALL", cursor = 0 },
			{ tab = "FOLLOWING", cursor = "92" },
			{ tab = "ALL", topicId = 1.5 },
		} :: { any }
	do
		expectError(state.feed:page(PLAYER, value))
	end
	expectError(state.feed:page(PLAYER, nil))
	expectError(state.feed:page({ UserId = 9 }, { tab = "ALL" }))
	assert(#state.paths == 0)

	state.feed:page(PLAYER, { tab = "ALL" })
	state.pausesOnWait = true
	local waiting = start(function()
		return state.feed:page(PLAYER, { tab = "FOLLOWING" })
	end)
	expectError(state.feed:page(PLAYER, { tab = "ALL" }))
	state.sessions[7] = nil
	state.feed:remove(7)
	state.now = 102
	assert(coroutine.resume(waiting.thread))
	expectError(waiting.result)
	assert(#state.paths == 1 and next(state.feed.allowedAt) == nil and next(state.feed.loading) == nil)
end

tests["가장 최근 글 번호가 커졌을 때만 알리고 실패하거나 작아져도 기준을 유지한다"] = function()
	for _, case in {
		{ first = 101, posted = 102 },
		{ first = nil, posted = 1 },
	} do
		local state = setup()
		local result
		state.respond = function(path, userId)
			assert(path == "/api/posts/latest-id?tab=ALL" and userId == 0, path)
			return result
		end
		local function check(latestId)
			result = { ok = true, data = { latestId = latestId } }
			return state.feed:checkLatest()
		end

		result = { ok = false, code = "SERVER_ERROR" }
		assert(state.feed:checkLatest() == nil)
		assert(check(case.first) == nil and check(case.first) == nil)
		result = { ok = false, code = "SERVER_ERROR" }
		assert(state.feed:checkLatest() == nil)
		assert(check(case.posted) == case.posted and check(case.posted) == nil)
		assert(check(nil) == nil and check(case.posted) == nil)
		assert(check(case.posted + 1) == case.posted + 1)
	end
end

tests["새 글을 찾으면 전체 피드의 첫 페이지만 다시 조회한다"] = function()
	local state = setup()
	local latestId = 101
	local respond = state.respond
	state.respond = function(path, userId)
		if path == "/api/posts/latest-id?tab=ALL" then
			return { ok = true, data = { latestId = latestId } }
		end
		return respond(path, userId)
	end
	local function countLoads(value)
		local before = #state.paths
		assert(state.feed:page(PLAYER, value).ok)
		return #state.paths - before
	end
	local first, second, topic = { tab = "ALL" }, { tab = "ALL", cursor = 92 }, { tab = "ALL", topicId = 7 }
	state.feed:checkLatest()
	assert(countLoads(first) == 1 and countLoads(second) == 1 and countLoads(topic) == 1)

	state.feed:checkLatest()
	assert(countLoads(first) == 0)
	latestId = 102
	assert(state.feed:checkLatest() == 102)
	assert(countLoads(first) == 1 and countLoads(second) == 0 and countLoads(topic) == 0)
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
