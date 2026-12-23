local LikeState = require("../src/client/LikeState")

local function setup()
	local context = { requests = {}, changes = 0, post = { id = 7, liked = false, likeCount = 3 } }
	context.state = LikeState.new({
		invoke = function(name, postId, liked)
			assert(name == "SetLike" and postId == 7)
			table.insert(context.requests, tostring(liked))
			return coroutine.yield()
		end,
		changed = function()
			context.changes += 1
		end,
	})
	return context
end

local function toggle(context)
	local thread = coroutine.create(function()
		context.state:toggle(context.post)
	end)
	assert(coroutine.resume(thread))
	return thread
end

local function respond(thread, response)
	assert(coroutine.resume(thread, response))
end

local function expectPost(context, liked, likeCount)
	local post = context.post
	assert(post.liked == liked and post.likeCount == likeCount, `{post.liked} {post.likeCount}`)
end

local function expectRequests(context, expected)
	local actual = table.concat(context.requests, " ")
	assert(actual == expected, actual)
end

local OK = { ok = true }
local FAILED = { ok = false, code = "SERVER_ERROR" }

local tests = {}

tests["응답이 오기 전에 화면이 먼저 바뀐다"] = function()
	local context = setup()
	local sending = toggle(context)
	expectPost(context, true, 4)
	assert(context.changes == 1)
	expectRequests(context, "true")
	respond(sending, OK)
	expectPost(context, true, 4)
	assert(coroutine.status(sending) == "dead" and context.state.errors[context.post] == nil)
end

tests["실패하면 원래대로 돌리고 다시 누르면 오류를 지운다"] = function()
	local context = setup()
	respond(toggle(context), FAILED)
	expectPost(context, false, 3)
	assert(context.state.errors[context.post] == "SERVER_ERROR" and context.changes == 2)
	respond(toggle(context), OK)
	expectPost(context, true, 4)
	assert(context.state.errors[context.post] == nil)
	expectRequests(context, "true true")
end

tests["보내는 중에 두 번 더 눌러 결과가 같으면 더 보내지 않는다"] = function()
	local context = setup()
	local sending = toggle(context)
	toggle(context)
	expectPost(context, false, 3)
	toggle(context)
	expectPost(context, true, 4)
	respond(sending, OK)
	assert(coroutine.status(sending) == "dead")
	expectRequests(context, "true")
end

tests["보내는 중에 결과가 달라지면 마지막 상태를 한 번 더 보낸다"] = function()
	local context = setup()
	local sending = toggle(context)
	toggle(context)
	respond(sending, OK)
	expectRequests(context, "true false")
	respond(sending, OK)
	assert(coroutine.status(sending) == "dead")
	expectPost(context, false, 3)
end

tests["두 번째 변경이 실패하면 처음 접수된 상태로 돌아간다"] = function()
	local context = setup()
	local sending = toggle(context)
	toggle(context)
	respond(sending, OK)
	respond(sending, FAILED)
	expectPost(context, true, 4)
	assert(context.state.errors[context.post] == "SERVER_ERROR")
	expectRequests(context, "true false")
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
