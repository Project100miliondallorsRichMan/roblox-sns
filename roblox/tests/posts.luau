local Handle = require("../src/server/Handle")
local Posts = require("../src/server/Posts")
local TextSubmission = require("../src/server/TextSubmission")

local PLAYER = { UserId = 7 }
local OUTFIT = { clothes = { Shirt = 11 } }

local function setup()
	local state = {
		time = 100,
		submitCalls = 0,
		requests = {},
		session = { handle = "minsu_01", hiddenUserIds = {} },
		readOutfit = function(userId)
			assert(userId == PLAYER.UserId)
			return OUTFIT
		end,
		respond = function()
			return { ok = true, data = { id = 101 } }
		end,
	}
	local function get()
		return state.session
	end
	local function filter(text)
		return text
	end
	local function now()
		return state.time
	end
	local submission = TextSubmission.new({ filter = filter, now = now })
	local function submitText(...)
		state.submitCalls += 1
		return submission:submit(...)
	end
	state.posts = Posts.new({
		get = get,
		readOutfit = function(userId)
			return state.readOutfit(userId)
		end,
		submitText = submitText,
		request = function(method, path, userId, body)
			table.insert(state.requests, { method = method, path = path, userId = userId, body = body })
			return state.respond()
		end,
		now = now,
	})
	state.handle = Handle.new({
		get = get,
		filter = filter,
		submitText = submitText,
		save = function(_, value)
			state.savedHandle = value
			return { ok = true, data = { handle = value } }
		end,
		now = now,
	})
	return state
end

local function expectCode(result, code)
	assert(not result.ok and result.code == code, `{code} 대신 {result.code}`)
end

local function expectBody(body, expected)
	for key, value in expected do
		assert(body[key] == value, key)
	end
	for key in body do
		assert(expected[key] ~= nil, key)
	end
end

local function startPaused(state, action)
	local respond = state.respond
	state.respond = function()
		coroutine.yield()
		return respond()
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

tests["화면이 보낸 outfit과 userId는 쓰지 않는다"] = function()
	local state = setup()
	local result = state.posts:create(PLAYER, {
		type = "OUTFIT",
		outfit = { clothes = { Shirt = 999 } },
		userId = 999,
		bgPreset = "MINT",
		caption = "오늘 코디",
		topicId = 7,
	})
	assert(result.ok and result.data.id == 101 and result.data.liked == false)
	local request = state.requests[1]
	assert(request.method == "POST" and request.path == "/api/posts" and request.userId == PLAYER.UserId)
	expectBody(request.body, { type = "OUTFIT", outfit = OUTFIT, caption = "오늘 코디", topicId = 7 })
end

tests["텍스트 카드는 코디를 읽지 않고 글 검사를 거친다"] = function()
	local state = setup()
	state.readOutfit = function()
		error("읽으면 안 됨")
	end
	for _, caption in { "", "  ", string.rep("가", 151) } do
		expectCode(state.posts:create(PLAYER, { type = "TEXT_CARD", bgPreset = "MINT", caption = caption }), "INVALID_TEXT")
	end
	expectCode(state.posts:create(PLAYER, { type = "TEXT_CARD", bgPreset = "MINT" }), "INVALID_TEXT")
	assert(#state.requests == 0)
	local caption = string.rep("가", 150)
	local card = { type = "TEXT_CARD", bgPreset = "MINT", caption = caption, outfit = {} }
	assert(state.posts:create(PLAYER, card).ok)
	expectBody(state.requests[1].body, { type = "TEXT_CARD", bgPreset = "MINT", caption = caption })
	expectCode(state.posts:create(PLAYER, card), "TEXT_COOLDOWN")
	assert(#state.requests == 1)
end

tests["글 없는 코디는 글 쿨타임과 글 검사 없이 저장한다"] = function()
	local state = setup()
	assert(state.posts:create(PLAYER, { type = "OUTFIT" }).ok)
	state.time += 10
	assert(state.posts:create(PLAYER, { type = "OUTFIT", caption = "" }).ok)
	assert(state.submitCalls == 0 and #state.requests == 2)
	expectBody(state.requests[2].body, { type = "OUTFIT", outfit = OUTFIT })
end

tests["글 없는 코디는 성공하고 10초가 지나야 다시 발행하고 글 있는 발행은 막지 않는다"] = function()
	local state = setup()
	local outfit = { type = "OUTFIT" }
	local respond = state.respond
	state.respond = function()
		return { ok = false, code = "SERVER_ERROR" }
	end
	expectCode(state.posts:create(PLAYER, outfit), "SERVER_ERROR")
	state.respond = respond
	assert(state.posts:create(PLAYER, { type = "OUTFIT", caption = "글" }).ok)
	assert(state.posts:create(PLAYER, outfit).ok)
	assert(#state.requests == 3)

	state.time += 9.9
	local readCount = 0
	state.readOutfit = function()
		readCount += 1
		return OUTFIT
	end
	expectCode(state.posts:create(PLAYER, outfit), "TEXT_COOLDOWN")
	expectCode(state.posts:create(PLAYER, { type = "OUTFIT", caption = "" }), "TEXT_COOLDOWN")
	assert(readCount == 0 and #state.requests == 3)
	state.time = 110
	assert(state.posts:create(PLAYER, outfit).ok)

	state.time = 160
	assert(state.posts:create(PLAYER, outfit).ok)
	assert(state.posts:create(PLAYER, { type = "OUTFIT", caption = "글" }).ok)
	assert(#state.requests == 6)
	state.posts:remove(PLAYER.UserId)
	assert(next(state.posts.allowedAt) == nil)
end

tests["코디를 읽지 못하면 저장하지 않고 바로 다시 시도할 수 있다"] = function()
	local state = setup()
	local readOutfit = state.readOutfit
	state.readOutfit = function()
		error("아바타 조회 장애")
	end
	expectCode(state.posts:create(PLAYER, { type = "OUTFIT" }), "SERVER_ERROR")
	expectCode(state.posts:create(PLAYER, { type = "OUTFIT", caption = "글" }), "SERVER_ERROR")
	assert(#state.requests == 0)
	state.readOutfit = readOutfit
	assert(state.posts:create(PLAYER, { type = "OUTFIT", caption = "글" }).ok)
end

tests["잘못된 postId는 백엔드를 부르지 않는다"] = function()
	local state = setup()
	for _, postId in { 0 / 0, math.huge, -math.huge, 1.5, 0, -1, 2 ^ 53 + 2, "101", {}, true } do
		expectCode(state.posts:delete(PLAYER, postId), "SERVER_ERROR")
	end
	expectCode(state.posts:delete(PLAYER, nil), "SERVER_ERROR")
	assert(#state.requests == 0)
	state.session = nil
	assert(state.posts:delete(PLAYER, 2 ^ 53).ok)
	local request = state.requests[1]
	assert(request.method == "DELETE" and request.path == "/api/posts/9007199254740992")
	assert(request.userId == PLAYER.UserId and request.body == nil)
	state.respond = function()
		return { ok = false, code = "NOT_FOUND" }
	end
	expectCode(state.posts:delete(PLAYER, 101), "NOT_FOUND")
end

tests["해금 배경은 점수 검사 없이 백엔드로 보낸다"] = function()
	for _, bgPreset in { "SUNSET", "NIGHT" } do
		local state = setup()
		local card = { type = "TEXT_CARD", bgPreset = bgPreset, caption = "글" }
		assert(state.posts:create(PLAYER, card).ok)
		expectBody(state.requests[1].body, card)
	end
end

tests["잘못된 작성 값은 백엔드를 부르지 않는다"] = function()
	local state = setup()
	local values = {
		"글",
		{},
		{ type = "VIDEO" },
		{ type = "TEXT_CARD", caption = "글" },
		{ type = "TEXT_CARD", caption = "글", bgPreset = "RED" },
	}
	for _, topicId in { 0 / 0, math.huge, 1.5, 0, -1, "7" } do
		table.insert(values, { type = "OUTFIT", topicId = topicId })
	end
	for _, value in values do
		expectCode(state.posts:create(PLAYER, value), "SERVER_ERROR")
	end
	expectCode(state.posts:create(PLAYER, nil), "SERVER_ERROR")
	assert(state.submitCalls == 0 and #state.requests == 0)
end

tests["등록이 안 됐거나 핸들이 없으면 작성할 수 없다"] = function()
	local state = setup()
	state.session.handle = nil
	expectCode(state.posts:create(PLAYER, { type = "OUTFIT" }), "SERVER_ERROR")
	state.session = nil
	expectCode(state.posts:create(PLAYER, { type = "OUTFIT" }), "SERVER_ERROR")
	assert(#state.requests == 0)
end

tests["작성과 삭제는 각각 하나씩만 처리하고 끝나면 다시 받는다"] = function()
	local state = setup()
	local function create()
		return state.posts:create(PLAYER, { type = "OUTFIT" })
	end
	local function delete()
		return state.posts:delete(PLAYER, 101)
	end
	local creating = startPaused(state, create)
	expectCode(create(), "SERVER_ERROR")
	local deleting = startPaused(state, delete)
	expectCode(delete(), "SERVER_ERROR")
	assert(#state.requests == 2)
	assert(coroutine.resume(creating.thread) and creating.result.ok)
	assert(coroutine.resume(deleting.thread) and deleting.result.ok)
	state.time += 10
	assert(create().ok and delete().ok)
end

tests["나갔다 돌아온 유저의 새 요청은 이전 요청이 끝나도 유지된다"] = function()
	local state = setup()
	local function create()
		return state.posts:create(PLAYER, { type = "OUTFIT" })
	end
	local before = startPaused(state, create)
	state.posts:remove(PLAYER.UserId)
	local after = startPaused(state, create)
	assert(coroutine.resume(before.thread))
	expectCode(create(), "SERVER_ERROR")
	assert(coroutine.resume(after.thread) and after.result.ok)
	state.time += 10
	assert(create().ok)
end

tests["글 작성 직후 핸들 변경은 막고 최초 설정은 허용한다"] = function()
	local state = setup()
	local card = { type = "TEXT_CARD", bgPreset = "SKY", caption = "글" }
	assert(state.posts:create(PLAYER, card).ok)
	expectCode(state.handle:set(PLAYER, "minsu_02"), "TEXT_COOLDOWN")
	assert(state.savedHandle == nil)
	state.time += 2
	state.session.handle = nil
	assert(state.handle:set(PLAYER, "minsu_02").ok)
	state.time += 58
	assert(state.posts:create(PLAYER, card).ok)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
