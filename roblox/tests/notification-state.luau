local NotificationState = require("../src/client/NotificationState")

local function page(ids, isRead, nextCursor)
	local notifications = {}
	for _, id in ids do
		table.insert(notifications, { id = id, read = isRead })
	end
	return { ok = true, notifications = notifications, nextCursor = nextCursor }
end

local function setup(responses)
	local context = { requests = {}, readOk = true }
	context.state = NotificationState.new({
		invoke = function(name, value)
			table.insert(context.requests, `{name}:{value}`)
			if name == "ReadNotifications" then
				return { ok = context.readOk, code = if context.readOk then nil else "SERVER_ERROR" }
			end
			assert(name == "GetNotifications", name)
			if context.pauses then
				coroutine.yield()
			end
			return table.remove(responses, 1)
		end,
		changed = function()
			context.shownLoading = context.state.loading
		end,
	})
	return context
end

local function expectState(context, ids, errorCode)
	local state = context.state
	assert(#state.notifications == #ids, `알림 {#state.notifications}개`)
	for index, id in ids do
		assert(state.notifications[index].id == id, `{index}번째 알림 {state.notifications[index].id}`)
	end
	assert(state.errorCode == errorCode and not state.loading and context.shownLoading == false, state.errorCode)
end

local function expectRequests(context, expected)
	local actual = table.concat(context.requests, " ")
	assert(actual == expected, actual)
end

local tests = {}

tests["열면 첫 페이지를 새로 읽고 읽지 않은 알림이 있을 때만 가장 큰 번호로 읽음 처리한다"] = function()
	local mixed = page({ 9, 8 }, true, nil)
	mixed.notifications[2].read = false
	local context = setup({ mixed, page({ 9, 8 }, true, nil), page({}, true, nil) })
	context.state:open()
	expectState(context, { 9, 8 })
	assert(context.state.notifications[2].read == false, "연 뒤에도 새 알림 표시가 남는다")
	expectRequests(context, "GetNotifications:nil ReadNotifications:9")
	context.state:open()
	expectState(context, { 9, 8 })
	context.state:open()
	expectState(context, {})
	expectRequests(context, "GetNotifications:nil ReadNotifications:9 GetNotifications:nil GetNotifications:nil")
end

tests["다음 페이지를 뒤에 붙이고 읽는 중이거나 마지막 페이지면 요청하지 않는다"] = function()
	local context = setup({ page({ 9, 8 }, true, 8), page({ 7 }, false, nil) })
	context.state:open()
	context.pauses = true
	local thread = coroutine.create(function()
		context.state:loadMore()
	end)
	assert(coroutine.resume(thread))
	assert(context.state.loading and context.shownLoading)
	context.state:loadMore()
	context.state:open()
	assert(coroutine.resume(thread))
	expectState(context, { 9, 8, 7 })
	context.state:loadMore()
	expectRequests(context, "GetNotifications:nil GetNotifications:8")
end

tests["조회에 실패하면 같은 위치부터 다시 읽고 읽음 처리에 실패해도 목록은 그대로다"] = function()
	local failure = { ok = false, code = "SERVER_ERROR" }
	local context = setup({ failure, page({ 9 }, false, 9), failure, page({ 8 }, true, nil) })
	context.readOk = false
	context.state:open()
	expectState(context, {}, "SERVER_ERROR")
	context.state:loadMore()
	expectState(context, { 9 })
	context.state:loadMore()
	expectState(context, { 9 }, "SERVER_ERROR")
	context.state:loadMore()
	expectState(context, { 9, 8 })
	expectRequests(
		context,
		"GetNotifications:nil GetNotifications:nil ReadNotifications:9 GetNotifications:9 GetNotifications:9"
	)
end

tests["알림 종류마다 누가 무엇을 했는지 보여 준다"] = function()
	for kind, expected in {
		LIKE = "@minsu_01님이 글을 좋아해요",
		COMMENT = "@minsu_01님이 글에 댓글을 남겼어요",
		FOLLOW = "@minsu_01님이 팔로우해요",
	} do
		local text = NotificationState.textFor({ type = kind, actorHandle = "minsu_01" })
		assert(text == expected, text)
	end
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
