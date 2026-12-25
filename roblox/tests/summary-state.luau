local SummaryState = require("../src/client/SummaryState")

local function setup(profile)
	local context = { changes = 0 }
	context.state = SummaryState.new({
		changed = function()
			context.changes += 1
		end,
	})
	if profile then
		context.state:show(profile)
	end
	return context
end

local function profile(handle, postCount, followerCount, followingCount)
	return { handle = handle, postCount = postCount, followerCount = followerCount, followingCount = followingCount }
end

local function expectText(state, expected)
	assert(state:text() == expected, state:text())
end

local tests = {}

tests["글을 쓰고 지우면 글 수만 바뀐다"] = function()
	local context = setup(profile("minsu_01", 3, 30, 5))
	context.state:add("postCount", 1)
	expectText(context.state, "글 4  팔로워 30  팔로잉 5")
	context.state:add("postCount", -1)
	expectText(context.state, "글 3  팔로워 30  팔로잉 5")
	assert(context.changes == 3)
end

tests["팔로우하고 취소하면 팔로잉 수만 바뀐다"] = function()
	local state = setup(profile("minsu_01", 3, 30, 5)).state
	state:add("followingCount", 1)
	expectText(state, "글 3  팔로워 30  팔로잉 6")
	state:add("followingCount", -1)
	expectText(state, "글 3  팔로워 30  팔로잉 5")
end

tests["내 프로필을 다시 받으면 받은 값으로 바꾸고 받은 프로필은 고치지 않는다"] = function()
	local state = setup(profile("minsu_01", 3, 30, 5)).state
	state:add("postCount", 1)
	local received = profile("minsu_02", 7, 31, 6)
	state:show(received)
	assert(state.handle == "minsu_02")
	expectText(state, "글 7  팔로워 31  팔로잉 6")
	state:add("postCount", 1)
	assert(received.postCount == 7)
end

tests["아직 불러오지 못했으면 더하거나 빼도 아무것도 바뀌지 않는다"] = function()
	local context = setup()
	context.state:add("postCount", 1)
	context.state:add("followingCount", -1)
	assert(context.changes == 0 and context.state.handle == nil)
end

tests["숫자는 0보다 작아지지 않는다"] = function()
	local state = setup(profile("minsu_01", 0, 0, 0)).state
	state:add("postCount", -1)
	expectText(state, "글 0  팔로워 0  팔로잉 0")
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
