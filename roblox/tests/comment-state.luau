local CommentState = require("../src/client/CommentState")

local MY_ID = 1
local FAILED = { ok = false, code = "SERVER_ERROR" }

local function page(ids, nextCursor)
	local comments = {}
	for _, id in ids do
		table.insert(comments, { id = id, authorId = 2 })
	end
	return { ok = true, comments = comments, nextCursor = nextCursor }
end

local function createPost(id)
	return { id = id, authorId = 3, commentCount = 4 }
end

local function setup()
	local context = { requests = {} }
	context.responses = {
		GetComments = function(_, cursor)
			return if cursor then page({ 8, 7 }, nil) else page({ 9, 8 }, 8)
		end,
		CreateComment = function(_, text)
			return { ok = true, comment = { id = 10, authorId = MY_ID, content = text } }
		end,
		DeleteComment = function()
			return { ok = true }
		end,
	}
	context.state = CommentState.new({
		userId = MY_ID,
		invoke = function(name, ...)
			table.insert(context.requests, `{name}:{(...)}`)
			return context.responses[name](...)
		end,
		changed = function() end,
	})
	return context
end

local function pause(context, name)
	local respond = context.responses[name]
	context.responses[name] = function(...)
		coroutine.yield()
		return respond(...)
	end
end

local function start(action)
	local thread = coroutine.create(action)
	assert(coroutine.resume(thread))
	return thread
end

local function expectComments(state, ids)
	assert(#state.comments == #ids, `댓글 {#state.comments}개`)
	for index, id in ids do
		assert(state.comments[index].id == id, `{index}번째 댓글 {state.comments[index].id}`)
	end
end

local tests = {}

tests["이어 읽을 때 겹치는 댓글은 한 번만 넣고 끝에서 멈춘다"] = function()
	local context = setup()
	local state = context.state
	state:open(createPost(101))
	expectComments(state, { 9, 8 })
	state:loadMore()
	expectComments(state, { 9, 8, 7 })
	state:loadMore()
	assert(#context.requests == 2)
	state:open(state.post)
	expectComments(state, { 9, 8 })
	assert(#context.requests == 3)
end

tests["읽지 못하면 오류를 남기고 첫 페이지부터 다시 읽는다"] = function()
	local context = setup()
	local state = context.state
	local respond = context.responses.GetComments
	context.responses.GetComments = function()
		return FAILED
	end
	state:open(createPost(101))
	assert(state.loadError == "SERVER_ERROR" and not state.isLoaded and not state.loading)
	context.responses.GetComments = respond
	state:loadMore()
	assert(state.loadError == nil and state.isLoaded)
	expectComments(state, { 9, 8 })
end

tests["다른 글을 열면 이전 글의 늦은 응답을 버린다"] = function()
	local context = setup()
	local state = context.state
	context.responses.GetComments = function(postId)
		return page({ postId * 10 }, nil)
	end
	pause(context, "GetComments")
	local loading = start(function()
		state:open(createPost(101))
	end)
	state:open(createPost(102))
	assert(coroutine.resume(loading))
	expectComments(state, {})
	assert(coroutine.resume(loading))
	expectComments(state, { 1020 })
	assert(not state.loading and state.isLoaded)
end

tests["작성에 성공하면 맨 앞에 넣고 개수를 늘린다"] = function()
	local context = setup()
	local state = context.state
	local post = createPost(101)
	state:open(post)
	assert(state:submit("예뻐요"))
	expectComments(state, { 10, 9, 8 })
	assert(state.comments[1].content == "예뻐요" and post.commentCount == 5)
	assert(state.submitError == nil and not state.saving)
end

tests["작성에 실패하면 목록과 개수를 그대로 두고 오류를 남긴다"] = function()
	local context = setup()
	local state = context.state
	local post = createPost(101)
	context.responses.CreateComment = function()
		return { ok = false, code = "TEXT_COOLDOWN" }
	end
	state:open(post)
	assert(not state:submit("예뻐요"))
	expectComments(state, { 9, 8 })
	assert(post.commentCount == 4 and state.submitError == "TEXT_COOLDOWN" and not state.saving)
	state:open(post)
	assert(state.submitError == "TEXT_COOLDOWN")
	state:open(createPost(102))
	assert(state.submitError == nil)
end

tests["저장 중에 다른 글을 열면 새 글 목록에 섞이지 않는다"] = function()
	for _, succeeds in { true, false } do
		local context = setup()
		local state = context.state
		local first, second = createPost(101), createPost(102)
		if not succeeds then
			context.responses.CreateComment = function()
				return FAILED
			end
		end
		pause(context, "CreateComment")
		state:open(first)
		local saving = start(function()
			state:submit("예뻐요")
		end)
		assert(state.saving and not state:submit("또 보내기"))
		state:open(second)
		assert(coroutine.resume(saving))
		expectComments(state, { 9, 8 })
		assert(first.commentCount == (if succeeds then 5 else 4) and second.commentCount == 4)
		assert(state.submitError == nil and not state.saving)
	end
end

tests["댓글 작성자와 글 작성자만 지울 수 있다"] = function()
	local state = setup().state
	local post = createPost(101)
	state:open(post)
	assert(state:canDelete({ id = 5, authorId = MY_ID }))
	assert(not state:canDelete({ id = 5, authorId = 2 }))
	post.authorId = MY_ID
	assert(state:canDelete({ id = 5, authorId = 2 }))
end

tests["지우지 못한 댓글은 그대로 남는다"] = function()
	local context = setup()
	local post = createPost(101)
	context.responses.DeleteComment = function()
		return FAILED
	end
	context.state:open(post)
	assert(not context.state:delete(9))
	expectComments(context.state, { 9, 8 })
	assert(post.commentCount == 4)
end

tests["지운 댓글은 늦게 온 조회 결과에도 다시 나오지 않는다"] = function()
	local context = setup()
	local state = context.state
	local post = createPost(101)
	state:open(post)
	pause(context, "GetComments")
	local loading = start(function()
		state:loadMore()
	end)
	assert(state:delete(8))
	expectComments(state, { 9 })
	assert(post.commentCount == 3)
	assert(coroutine.resume(loading))
	expectComments(state, { 9, 7 })
end

local function respondWithAuthors(context)
	context.responses.GetComments = function(_, cursor)
		return if cursor
			then { ok = true, comments = { { id = 7, authorId = 20 }, { id = 6, authorId = 10 } } }
			else { ok = true, comments = { { id = 9, authorId = 20 }, { id = 8, authorId = 10 } }, nextCursor = 8 }
	end
end

tests["차단하면 불러온 댓글에서 그 유저의 댓글만 빠진다"] = function()
	local context = setup()
	local state = context.state
	respondWithAuthors(context)
	state:open(createPost(101))
	state:loadMore()
	state:setHidden(20, true)
	expectComments(state, { 8, 6 })
end

tests["차단 전에 시작한 조회의 늦은 응답에서도 그 유저의 댓글을 뺀다"] = function()
	local context = setup()
	local state = context.state
	respondWithAuthors(context)
	state:open(createPost(101))
	pause(context, "GetComments")
	local loading = start(function()
		state:loadMore()
	end)
	state:setHidden(20, true)
	assert(coroutine.resume(loading))
	expectComments(state, { 8, 6 })
end

tests["차단을 해제하면 다음 조회부터 그 유저의 댓글이 들어온다"] = function()
	local context = setup()
	local state = context.state
	respondWithAuthors(context)
	state:open(createPost(101))
	state:setHidden(20, true)
	state:setHidden(20, false)
	expectComments(state, { 8 })
	state:open(state.post)
	expectComments(state, { 9, 8 })
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
