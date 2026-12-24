local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local FeedState = require("../src/client/FeedState")

local function loadClient(name)
	return luau.load(fs.readFile(`roblox/src/client/{name}.luau`), {
		debugName = name,
		environment = {
			Color3 = roblox.Color3,
			UDim = roblox.UDim,
			UDim2 = roblox.UDim2,
			Vector2 = roblox.Vector2,
			game = { GetService = function() end },
			script = { Parent = setmetatable({}, {
				__index = function(_, module)
					return module
				end,
			}) },
			task = {
				spawn = function(action, ...)
					coroutine.wrap(action)(...)
				end,
			},
			require = function(module)
				return if module == "FeedState" then FeedState else { new = function() end }
			end,
		},
	})()
end

local Feed = loadClient("Feed")
local Topic = loadClient("Topic")

local function createNode(properties)
	local signal = { Connect = function() end }
	properties.Activated = signal
	function properties:FindFirstChild(name)
		return self[name]
	end
	function properties:GetPropertyChangedSignal()
		return signal
	end
	return properties
end

local function createRemotes(respond)
	local remotes = {}
	function remotes:WaitForChild(name)
		return {
			InvokeServer = function(_, value)
				return respond(name, value)
			end,
		}
	end
	return remotes
end

local function page(ids, nextCursor)
	local posts = {}
	for _, id in ids do
		table.insert(posts, { id = id })
	end
	return { ok = true, posts = posts, nextCursor = nextCursor }
end

local function setup()
	local context = { requests = {}, meCalls = 0, changes = 0, me = { ok = true, canLoadEndlessly = true } }
	context.respond = function(value)
		return if value.cursor then page({ 2, 1 }, nil) else page({ 4, 3 }, 3)
	end
	context.state = FeedState.new({
		invoke = function(name, value)
			if name == "GetMe" then
				context.meCalls += 1
				if context.pausesMe then
					coroutine.yield()
				end
				return context.me
			end
			if name == "DeletePost" then
				return { ok = not context.deleteFails }
			end
			assert(name == "GetFeed", name)
			local topic = if value.topicId then `#{value.topicId}` else ""
			table.insert(context.requests, `{value.tab}{topic}:{value.cursor}`)
			return context.respond(value)
		end,
		changed = function()
			context.changes += 1
		end,
	})
	return context
end

local function pause(context)
	local respond = context.respond
	context.respond = function(value)
		coroutine.yield()
		return respond(value)
	end
end

local function start(action)
	local thread = coroutine.create(action)
	assert(coroutine.resume(thread))
	return thread
end

local function expectPosts(state, ids)
	assert(#state.posts == #ids, `글 {#state.posts}개`)
	for index, id in ids do
		assert(state.posts[index].id == id, `{index}번째 글 {state.posts[index].id}`)
	end
end

local function expectRequests(context, expected)
	local actual = table.concat(context.requests, " ")
	assert(actual == expected, actual)
end

local tests = {}

tests["다음 페이지를 이어 붙이고 마지막 페이지 뒤에는 부르지 않는다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL")
	expectPosts(state, { 4, 3 })
	assert(state.isLoaded and state.canLoadEndlessly == true and not state.loading)
	state:loadMore()
	expectPosts(state, { 4, 3, 2, 1 })
	local changes = context.changes
	state:loadMore()
	expectRequests(context, "ALL:nil ALL:3")
	assert(context.meCalls == 1 and context.changes == changes)
end

tests["글이 모두 걸러진 페이지 뒤에도 이어 읽는다"] = function()
	local context = setup()
	context.respond = function(value)
		return if value.cursor then page({ 1 }, nil) else page({}, 9)
	end
	context.state:select("ALL")
	expectPosts(context.state, {})
	context.state:loadMore()
	expectPosts(context.state, { 1 })
	expectRequests(context, "ALL:nil ALL:9")
end

tests["읽는 중에 탭을 바꾸면 이전 응답을 버리고 요청은 하나씩만 보낸다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL")
	context.respond = function(value)
		return if value.tab == "ALL" then page({ 2 }, 2) else page({ 7 }, nil)
	end
	pause(context)
	local loading = start(function()
		state:loadMore()
	end)
	state:loadMore()
	state:select("FOLLOWING")
	assert(state.loading and #context.requests == 2)
	expectPosts(state, {})
	assert(coroutine.resume(loading))
	expectPosts(state, {})
	assert(coroutine.resume(loading))
	expectPosts(state, { 7 })
	assert(not state.loading and state.nextCursor == nil)
	expectRequests(context, "ALL:nil ALL:3 FOLLOWING:nil")
end

tests["읽는 중에 같은 탭을 다시 누르면 첫 페이지부터 다시 읽는다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL")
	pause(context)
	local loading = start(function()
		state:loadMore()
	end)
	state:select("ALL")
	assert(coroutine.resume(loading))
	expectPosts(state, {})
	assert(coroutine.resume(loading))
	expectPosts(state, { 4, 3 })
	expectRequests(context, "ALL:nil ALL:3 ALL:nil")
end

tests["접속 정보를 기다리는 중에 탭을 바꾸면 새 탭만 읽는다"] = function()
	local context = setup()
	context.pausesMe = true
	local loading = start(function()
		context.state:select("ALL")
	end)
	context.state:select("FOLLOWING")
	assert(coroutine.resume(loading))
	expectPosts(context.state, { 4, 3 })
	expectRequests(context, "FOLLOWING:nil")
	assert(context.meCalls == 1)
end

tests["지운 글은 바로 빠지고 새로고침해도 다시 나오지 않는다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL")
	assert(state:delete(4))
	expectPosts(state, { 3 })
	state:select("ALL")
	expectPosts(state, { 3 })
end

tests["지우지 못한 글은 그대로 남는다"] = function()
	local context = setup()
	context.deleteFails = true
	context.state:select("ALL")
	assert(not context.state:delete(4))
	expectPosts(context.state, { 4, 3 })
end

tests["방금 쓴 글은 전체 탭에서만 맨 위에 나온다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL")
	state:add({ id = 5 })
	expectPosts(state, { 5, 4, 3 })
	state:loadMore()
	expectPosts(state, { 5, 4, 3, 2, 1 })
	state:select("FOLLOWING")
	state:add({ id = 6 })
	expectPosts(state, { 4, 3 })
end

tests["첫 페이지를 읽는 중에 쓴 글이 응답에도 있으면 한 번만 보인다"] = function()
	local context = setup()
	pause(context)
	local loading = start(function()
		context.state:select("ALL")
	end)
	context.state:add({ id = 4 })
	assert(coroutine.resume(loading))
	expectPosts(context.state, { 4, 3 })
end

tests["주제를 고르면 그 주제의 글만 이어 읽고 전체 탭으로 돌아온다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL", 7)
	state:loadMore()
	expectPosts(state, { 4, 3, 2, 1 })
	state:select("ALL")
	assert(state.topicId == nil)
	expectRequests(context, "ALL#7:nil ALL#7:3 ALL:nil")
end

tests["읽는 중에 주제로 바꾸면 이전 응답을 버린다"] = function()
	local context = setup()
	local state = context.state
	pause(context)
	local loading = start(function()
		state:select("ALL")
	end)
	state:select("ALL", 7)
	assert(coroutine.resume(loading))
	expectPosts(state, {})
	assert(coroutine.resume(loading))
	expectPosts(state, { 4, 3 })
	expectRequests(context, "ALL:nil ALL#7:nil")
end

tests["주제를 보는 중에 쓴 글은 그 주제에 참여한 글만 맨 위에 나온다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL", 7)
	state:add({ id = 5 })
	state:add({ id = 6, topicId = 8 })
	state:add({ id = 7, topicId = 7 })
	expectPosts(state, { 7, 4, 3 })
end

tests["실패하면 읽은 글을 남기고 같은 위치부터 다시 읽는다"] = function()
	local context = setup()
	local state = context.state
	context.me = { ok = false, code = "SERVER_ERROR" }
	state:select("ALL")
	assert(state.errorCode == "SERVER_ERROR" and not state.isLoaded and #context.requests == 0)
	context.me = { ok = true, canLoadEndlessly = false }
	state:loadMore()
	assert(state.errorCode == nil and state.canLoadEndlessly == false)

	local respond = context.respond
	context.respond = function()
		return { ok = false, code = "SERVER_ERROR" }
	end
	state:loadMore()
	assert(state.errorCode == "SERVER_ERROR" and not state.loading)
	expectPosts(state, { 4, 3 })
	context.respond = respond
	state:loadMore()
	assert(state.errorCode == nil)
	expectPosts(state, { 4, 3, 2, 1 })
	expectRequests(context, "ALL:nil ALL:3 ALL:3")
end

tests["화면에 보이는 카드에 위아래 한 장씩만 더한다"] = function()
	for _, case in
		{
			{ 0, 200, 60, 1, 3 },
			{ 1000, 200, 60, 10, 13 },
			{ 1050, 200, 60, 10, 14 },
			{ 5800, 200, 60, 58, 60 },
			{ 0, 200, 0, 1, 0 },
		}
	do
		local first, last = FeedState.visibleRange(case[1], case[2], 100, case[3])
		assert(first == case[4] and last == case[5], `{case[1]}: {first}~{last}`)
	end
end

local function respondWithAuthors(context)
	context.respond = function(value)
		return if value.cursor
			then { ok = true, posts = { { id = 2, authorId = 20 }, { id = 1, authorId = 10 } } }
			else { ok = true, posts = { { id = 4, authorId = 20 }, { id = 3, authorId = 10 } }, nextCursor = 3 }
	end
end

tests["전체 탭에서 본 글보다 큰 번호가 와야 새 글이 있다"] = function()
	local state = setup().state
	state:setLatest(5)
	assert(not state:hasNewPosts(), "불러오기 전")
	state:select("ALL")
	assert(not state:hasNewPosts(), "불러온 직후")
	state:setLatest(4)
	assert(not state:hasNewPosts(), "이미 본 글")
	state:setLatest(5)
	assert(not state:hasNewPosts(), "불러오기 전에 온 번호")
	state:setLatest(6)
	assert(state:hasNewPosts(), "새 글")
	state:loadMore()
	assert(state:hasNewPosts(), "다음 페이지를 읽은 뒤")
end

tests["팔로잉 탭과 주제별 보기에서는 새 글을 알리지 않고 전체 탭은 새로 읽는다"] = function()
	local state = setup().state
	for _, topicId in { false, 7 } do
		state:select(if topicId then "ALL" else "FOLLOWING", topicId or nil)
		state:setLatest(state.latestId + 10)
		assert(not state:hasNewPosts())
		state:select("ALL")
		assert(not state:hasNewPosts())
		state:setLatest(state.latestId + 1)
		assert(state:hasNewPosts())
	end
end

tests["다른 탭에서 본 글이 전체 탭에 없으면 새 글로 알린다"] = function()
	local context = setup()
	local state = context.state
	context.respond = function(value)
		return if value.tab == "ALL" and not value.topicId then page({ 4, 3 }, 3) else page({ 9 }, nil)
	end
	for _, topicId in { false, 7 } do
		state:select(if topicId then "ALL" else "FOLLOWING", topicId or nil)
		state:select("ALL")
		state:setLatest(state.latestId + 8)
		assert(state:hasNewPosts())
	end
end

tests["내가 쓴 글의 번호로는 새 글을 알리지 않고 그 글을 지워도 같다"] = function()
	local state = setup().state
	state:select("ALL")
	state:setLatest(5)
	assert(state:hasNewPosts())
	state:add({ id = 5 })
	assert(not state:hasNewPosts(), "작성 응답이 늦게 온 뒤")
	assert(state:delete(5))
	assert(not state:hasNewPosts(), "지운 뒤")
	state:select("FOLLOWING")
	state:add({ id = 6 })
	state:select("ALL")
	state:setLatest(6)
	assert(not state:hasNewPosts(), "다른 탭에서 쓴 글")
end

tests["새로 읽으면 새 글이 응답에 없어도 다시 알리지 않는다"] = function()
	local context = setup()
	local state = context.state
	state:select("ALL")
	state:setLatest(9)
	assert(state:hasNewPosts())
	pause(context)
	local thread = start(function()
		state:select("ALL")
	end)
	assert(not state:hasNewPosts(), "읽는 중")
	assert(coroutine.resume(thread))
	expectPosts(state, { 4, 3 })
	assert(not state:hasNewPosts(), "읽은 뒤")
end

tests["차단하면 불러온 글에서 그 유저의 글만 빠진다"] = function()
	local context = setup()
	local state = context.state
	respondWithAuthors(context)
	state:select("ALL")
	state:loadMore()
	local changes = context.changes
	state:setHidden(20, true)
	expectPosts(state, { 3, 1 })
	assert(context.changes == changes + 1)
end

tests["차단 전에 시작한 조회의 늦은 응답에서도 그 유저의 글을 뺀다"] = function()
	local context = setup()
	local state = context.state
	respondWithAuthors(context)
	state:select("ALL")
	pause(context)
	local loading = start(function()
		state:loadMore()
	end)
	state:setHidden(20, true)
	assert(coroutine.resume(loading))
	expectPosts(state, { 3, 1 })
end

tests["차단을 해제하면 다음 조회부터 그 유저의 글이 들어온다"] = function()
	local context = setup()
	local state = context.state
	respondWithAuthors(context)
	state:select("ALL")
	state:setHidden(20, true)
	state:setHidden(20, false)
	expectPosts(state, { 3 })
	state:select("ALL")
	expectPosts(state, { 4, 3 })
end

local function startFeed(context)
	local list = createNode({
		AbsoluteWindowSize = roblox.Vector2.zero,
		MoreButton = createNode({}),
		Template = createNode({ Body = createNode({}) }),
	})
	local function createTab()
		return createNode({ Indicator = {} })
	end
	local screen = createNode({ List = list, AllTab = createTab(), FollowingTab = createTab() })
	local app = createNode({ Content = { Feed = screen } })
	return Feed.start(app, createRemotes(function(name, value)
		if name == "GetMe" then
			return context.me
		end
		table.insert(context.requests, `{value.tab}:{value.cursor}`)
		return context.respond(value)
	end))
end

tests["접속이 회복되면 실패한 피드만 다시 읽는다"] = function()
	local context = setup()
	context.me = { ok = false, code = "SERVER_ERROR" }
	local feed = startFeed(context)
	expectRequests(context, "")
	context.me = { ok = true, canLoadEndlessly = true }
	feed.retry()
	expectRequests(context, "ALL:nil")
	feed.retry()
	expectRequests(context, "ALL:nil")
end

tests["읽는 중인 피드는 접속이 회복돼도 다시 읽지 않는다"] = function()
	local context = setup()
	pause(context)
	startFeed(context).retry()
	expectRequests(context, "ALL:nil")
end

local function startTopic(respond)
	local function createFrame()
		return createNode({
			Size = roblox.UDim2.fromOffset(0, 40),
			TitleButton = createNode({}),
			JoinButton = createNode({}),
		})
	end
	local panel = createFrame()
	local list = { Position = roblox.UDim2.new(), Size = roblox.UDim2.new() }
	local content = {
		Feed = createNode({ Topic = createFrame(), List = list }),
		RightPanel = createNode({ Visible = true, Topic = panel }),
	}
	local retry = Topic.start(createNode({ Content = content }), createRemotes(respond), nil, function() end)
	return retry, panel
end

tests["접속이 회복되면 실패한 주제만 다시 읽는다"] = function()
	local calls = 0
	local response = { ok = false }
	local retry, panel = startTopic(function()
		calls += 1
		return response
	end)
	response = { ok = true, topic = { id = 7, title = "겨울 코디" } }
	retry()
	assert(calls == 2 and panel.TitleButton.Text == "겨울 코디")
	retry()
	assert(calls == 2)
end

tests["읽는 중이거나 오늘의 주제가 없으면 접속이 회복돼도 다시 읽지 않는다"] = function()
	local calls = 0
	local pauses = false
	local function respond()
		calls += 1
		if pauses then
			coroutine.yield()
		end
		return { ok = true }
	end
	startTopic(respond)()
	assert(calls == 1)
	pauses = true
	startTopic(respond)()
	assert(calls == 2)
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
