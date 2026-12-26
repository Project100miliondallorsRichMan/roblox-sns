local Likes = require("../src/server/Likes")
local Profiles = require("../src/server/Profiles")
local TextSubmission = require("../src/server/TextSubmission")

local PLAYER = { UserId = 7 }
local OTHER_PLAYER = { UserId = 8 }
local TARGET_ID = 123
local INVALID_IDS = { 0 / 0, math.huge, -math.huge, 1.5, 0, -1, 2 ^ 53 + 2, "123", {}, true }

local function setup()
	local state = {
		filterCalls = 0,
		requests = {},
		session = { hiddenUserIds = {} },
		markLiked = function(userId, posts)
			for _, post in posts do
				post.liked = userId == PLAYER.UserId and post.id == 101
			end
		end,
		respond = function(request)
			if request.method == "PATCH" then
				return { ok = true, data = request.body }
			end
			return {
				ok = true,
				data = {
					userId = TARGET_ID,
					isFollowing = request.userId == PLAYER.UserId,
					posts = { { id = 101 }, { id = 100 } },
				},
			}
		end,
	}
	local submission = TextSubmission.new({
		filter = function(text)
			state.filterCalls += 1
			return text
		end,
		now = function()
			return 100
		end,
	})
	state.profiles = Profiles.new({
		get = function()
			return state.session
		end,
		submitText = function(...)
			return submission:submit(...)
		end,
		request = function(method, path, userId, body, canWait)
			local request = { method = method, path = path, userId = userId, body = body, canWait = canWait }
			table.insert(state.requests, request)
			return state.respond(request)
		end,
		markLiked = function(userId, posts)
			state.markLiked(userId, posts)
		end,
	})
	return state
end

local function expectCode(result, code)
	assert(not result.ok and result.data == nil and result.code == code, `{code} 대신 {result.code}`)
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

tests["형식이 틀린 handle과 cursor는 백엔드를 부르지 않는다"] = function()
	local state = setup()
	for _, handle in { "../likes", "a?b", "a/b", "abc\n", "Minsu", "ab", string.rep("a", 21), "", 123, {} } do
		expectCode(state.profiles:get(PLAYER, handle), "NOT_FOUND")
	end
	expectCode(state.profiles:get(PLAYER, nil), "NOT_FOUND")
	for _, cursor in INVALID_IDS do
		expectCode(state.profiles:get(PLAYER, "minsu_01", cursor), "SERVER_ERROR")
	end
	expectCode(state.profiles:get(PLAYER, "minsu_01", false), "SERVER_ERROR")
	assert(#state.requests == 0)
end

tests["프로필은 기다릴 수 있는 요청으로 조회하고 보는 유저의 liked를 넣는다"] = function()
	local state = setup()
	local result = state.profiles:get(PLAYER, "minsu_01")
	assert(result.ok and result.data.posts[1].liked == true and result.data.posts[2].liked == false)
	assert(state.profiles:get(PLAYER, string.rep("a", 20), 2 ^ 53).ok)
	local first, second = state.requests[1], state.requests[2]
	assert(first.method == "GET" and first.path == "/api/users/minsu_01")
	assert(first.userId == PLAYER.UserId and first.body == nil and first.canWait == true)
	assert(second.path == `/api/users/{string.rep("a", 20)}?cursor=9007199254740992`)
end

tests["좋아요 조회에 실패해도 프로필은 성공하고 liked는 false다"] = function()
	for _, respond in {
		function()
			return { ok = false, code = "SERVER_ERROR" }
		end,
		function()
			error("연결 실패")
		end,
	} do
		local state = setup()
		local calls = 0
		local likes = Likes.new({
			get = function()
				return state.session
			end,
			findLiked = function()
				calls += 1
				return respond().data.liked
			end,
			wait = function() end,
		})
		state.markLiked = function(userId, posts)
			likes:mark(userId, posts)
		end
		local result = state.profiles:get(PLAYER, "minsu_01")
		assert(result.ok and calls == 1 and #result.data.posts == 2)
		assert(result.data.posts[1].liked == false and result.data.posts[2].liked == false)
	end
end

tests["숨긴 유저의 프로필은 NOT_FOUND다"] = function()
	local state = setup()
	state.session.hiddenUserIds = { 5, TARGET_ID }
	expectCode(state.profiles:get(PLAYER, "minsu_01"), "NOT_FOUND")
	state.session.hiddenUserIds = { 5 }
	assert(state.profiles:get(PLAYER, "minsu_01").ok)
end

tests["두 유저가 같은 프로필을 보면 각자의 isFollowing을 받는다"] = function()
	local state = setup()
	assert(state.profiles:get(PLAYER, "minsu_01").data.isFollowing == true)
	assert(state.profiles:get(OTHER_PLAYER, "minsu_01").data.isFollowing == false)
	assert(#state.requests == 2)
end

tests["빈 소개글은 필터링 없이 저장하고 쿨타임을 시작한다"] = function()
	local state = setup()
	local result = state.profiles:setBio(PLAYER, "")
	assert(result.ok and state.filterCalls == 0)
	local request = state.requests[1]
	assert(request.method == "PATCH" and request.path == "/api/users/me/profile")
	assert(request.userId == PLAYER.UserId and request.body.bio == "")
	expectCode(state.profiles:setBio(PLAYER, "코디 기록장"), "TEXT_COOLDOWN")
	assert(#state.requests == 1)
end

tests["소개글은 줄바꿈 없이 80자까지만 받는다"] = function()
	local state = setup()
	for _, bio in { "첫 줄\n둘째 줄", "첫 줄\r둘째 줄", "\n", string.rep("가", 81), 123, {} } do
		expectCode(state.profiles:setBio(PLAYER, bio), "INVALID_TEXT")
	end
	expectCode(state.profiles:setBio(PLAYER, nil), "INVALID_TEXT")
	assert(state.filterCalls == 0 and #state.requests == 0)
	local bio = string.rep("가", 80)
	assert(state.profiles:setBio(PLAYER, bio).data.bio == bio)
	assert(state.filterCalls == 1)
end

tests["잘못된 userId와 following은 백엔드를 부르지 않는다"] = function()
	local state = setup()
	for _, userId in INVALID_IDS do
		expectCode(state.profiles:setFollow(PLAYER, userId, true), "SERVER_ERROR")
	end
	expectCode(state.profiles:setFollow(PLAYER, nil, true), "SERVER_ERROR")
	for _, following in { "true", 1, {} } do
		expectCode(state.profiles:setFollow(PLAYER, TARGET_ID, following), "SERVER_ERROR")
	end
	expectCode(state.profiles:setFollow(PLAYER, TARGET_ID, nil), "SERVER_ERROR")
	assert(#state.requests == 0)
end

tests["숨긴 유저는 팔로우할 수 없고 언팔로우는 할 수 있다"] = function()
	local state = setup()
	assert(state.profiles:setFollow(PLAYER, 2 ^ 53, true).ok)
	local follow = state.requests[1]
	assert(follow.method == "PUT" and follow.path == "/api/users/9007199254740992/follow")
	assert(follow.userId == PLAYER.UserId)
	state.session.hiddenUserIds = { TARGET_ID }
	expectCode(state.profiles:setFollow(PLAYER, TARGET_ID, true), "NOT_FOUND")
	assert(#state.requests == 1)
	assert(state.profiles:setFollow(PLAYER, TARGET_ID, false).ok)
	assert(state.requests[2].method == "DELETE" and state.requests[2].path == "/api/users/123/follow")
end

tests["등록이 안 된 유저는 백엔드를 부르지 않는다"] = function()
	local state = setup()
	state.session = nil
	expectCode(state.profiles:get(PLAYER, "minsu_01"), "SERVER_ERROR")
	expectCode(state.profiles:setFollow(PLAYER, TARGET_ID, true), "SERVER_ERROR")
	expectCode(state.profiles:setBio(PLAYER, "소개"), "SERVER_ERROR")
	expectCode(state.profiles:setBorder(PLAYER, "SILVER"), "SERVER_ERROR")
	assert(#state.requests == 0)
end

tests["조회와 팔로우와 소개글과 테두리는 유저마다 각각 하나씩만 처리한다"] = function()
	local state = setup()
	local actions = {
		function(player)
			return state.profiles:get(player, "minsu_01")
		end,
		function(player)
			return state.profiles:setFollow(player, TARGET_ID, true)
		end,
		function(player)
			return state.profiles:setBio(player, "소개")
		end,
		function(player)
			return state.profiles:setBorder(player, "SILVER")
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
	assert(#state.requests == 8)
	for _, request in paused do
		assert(coroutine.resume(request.thread) and request.result.ok)
	end
	assert(actions[1](PLAYER).ok and actions[2](PLAYER).ok)
end

tests["나갔다 돌아온 유저의 새 요청은 이전 요청이 끝나도 유지된다"] = function()
	local state = setup()
	local actions = {
		function()
			return state.profiles:get(PLAYER, "minsu_01")
		end,
		function()
			return state.profiles:setFollow(PLAYER, TARGET_ID, true)
		end,
	}
	for _, action in actions do
		local before = startPaused(state, action)
		state.profiles:remove(PLAYER.UserId)
		local after = startPaused(state, action)
		assert(coroutine.resume(before.thread))
		expectCode(action(), "SERVER_ERROR")
		assert(coroutine.resume(after.thread) and after.result.ok)
		assert(action().ok)
	end
end

tests["테두리는 필터링과 쿨타임 없이 저장하고 빈 값으로 뺄 수 있다"] = function()
	local state = setup()
	for index, border in { "SILVER", "GOLD", "" } do
		local result = state.profiles:setBorder(PLAYER, border)
		assert(result.ok and result.data.border == border)
		local request = state.requests[index]
		assert(request.method == "PATCH" and request.path == "/api/users/me/profile")
		assert(request.userId == PLAYER.UserId and request.body.border == border)
		assert(request.body.handle == nil and request.body.bio == nil)
	end
	assert(state.filterCalls == 0)
	assert(state.profiles:setBio(PLAYER, "소개").ok)
end

tests["없는 테두리는 백엔드를 부르지 않는다"] = function()
	local state = setup()
	for _, border in { "BRONZE", "silver", 1, {}, true } do
		expectCode(state.profiles:setBorder(PLAYER, border), "SERVER_ERROR")
	end
	expectCode(state.profiles:setBorder(PLAYER, nil), "SERVER_ERROR")
	assert(#state.requests == 0)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
