local Comments = require("../src/server/Comments")
local Feed = require("../src/server/Feed")
local LikeStatus = require("../src/server/LikeStatus")
local Likes = require("../src/server/Likes")
local Notifications = require("../src/server/Notifications")
local Posts = require("../src/server/Posts")
local Profiles = require("../src/server/Profiles")
local Registration = require("../src/server/Registration")
local TextSubmission = require("../src/server/TextSubmission")
local UserLists = require("../src/server/UserLists")

local REQUEST_LIMIT = 400
local MAX_PLAYERS = 34
local SIMULATED_SECONDS = 600
local WINDOW_SECONDS = 60
local RESPONSE_SECONDS = 0.1
local LIKE_FLUSH_SECONDS = 5
local LATEST_CHECK_SECONDS = 25
local FIRST_POST_ID = 1000
local FEED_PAGE_SIZE = 10
local PROFILE_PAGE_SIZE = 12

type Behavior = { [string]: number }
type Load = { peak: number, joinPeak: number, byPath: { [string]: number } }
type Request = (string, string, number, { [string]: any }?) -> any

local NORMAL: Behavior = {
	moreFeed = 1,
	like = 2,
	openComments = 0.5,
	openProfile = 0.5,
	openFollowing = 0.5,
	openNotifications = 0.2,
	createPost = 0.1,
	createComment = 0.1,
	follow = 0.1,
	search = 0.1,
	rejoin = 0.1,
	editProfile = 0.02,
}
local ACTIVE: Behavior = {}
for name, perMinute in NORMAL do
	ACTIVE[name] = perMinute * 2
end

local function newClock()
	local clock = { time = 0 }
	local sleeping = {}

	function clock.now(): number
		return clock.time
	end

	function clock.wait(seconds: number)
		local wakeAt = clock.time + math.max(seconds, 0)
		local index = #sleeping + 1
		while index > 1 and sleeping[index - 1].wakeAt > wakeAt do
			index -= 1
		end
		table.insert(sleeping, index, { wakeAt = wakeAt, thread = coroutine.running() })
		coroutine.yield()
	end

	function clock.spawn(work: () -> ())
		local thread = coroutine.create(work)
		assert(coroutine.resume(thread))
	end

	function clock.run(untilSeconds: number)
		while sleeping[1] and sleeping[1].wakeAt <= untilSeconds do
			local nextUp = table.remove(sleeping, 1)
			clock.time = nextUp.wakeAt
			assert(coroutine.resume(nextUp.thread))
		end
		clock.time = untilSeconds
	end

	return clock
end

local function newBackend(clock: any)
	local backend = { sent = {} }
	local latestId = FIRST_POST_ID

	local function pageBefore(path: string, size: number)
		local newest = (tonumber(string.match(path, "cursor=(%d+)")) or latestId + 1) - 1
		local posts = {}
		for id = newest, math.max(newest - size + 1, 1), -1 do
			table.insert(posts, { id = id, authorId = id })
		end
		return posts, if #posts == size then posts[size].id else nil
	end

	local function respond(method: string, path: string): any
		local route = `{method} {string.split(path, "?")[1]}`
		if route == "POST /api/users/sync" then
			return { handle = "user", hiddenUserIds = {} }
		elseif route == "GET /api/posts" then
			local posts, nextCursor = pageBefore(path, FEED_PAGE_SIZE)
			return { posts = posts, nextCursor = nextCursor }
		elseif route == "GET /api/posts/latest-id" then
			return { latestId = latestId }
		elseif route == "POST /api/posts" then
			latestId += 1
			return { id = latestId }
		elseif route == "POST /api/likes/status" then
			return { liked = {} }
		elseif route == "POST /api/notifications/unread" then
			return { userIds = {} }
		elseif route == "GET /api/users" then
			return { users = {} }
		elseif route == "GET /api/notifications" then
			return { notifications = { { id = 1, read = false } } }
		elseif string.match(route, "^GET /api/posts/%d+/comments$") then
			return { comments = {} }
		elseif string.match(route, "^GET /api/users/user_%d+$") then
			local posts, nextCursor = pageBefore(path, PROFILE_PAGE_SIZE)
			return { userId = 1, posts = posts, nextCursor = nextCursor }
		end
		return {}
	end

	function backend.request(method: string, path: string, _userId: number, _body: { [string]: any }?): any
		local withoutCursor = string.gsub(path, "[?&]cursor=%d+", "")
		local kind = string.gsub(withoutCursor, "%d+", "N")
		table.insert(backend.sent, { at = clock.now(), kind = `{method} {kind}` })
		clock.wait(RESPONSE_SECONDS)
		return { ok = true, data = respond(method, path) }
	end

	function backend.count(kind: string): number
		local count = 0
		for _, sent in backend.sent do
			if sent.kind == kind then
				count += 1
			end
		end
		return count
	end

	return backend
end

local function startServer(clock: any, request: Request, userIds: { number })
	local registration = Registration.new({
		sync = function(player)
			return request("POST", "/api/users/sync", player.UserId)
		end,
		wait = clock.wait,
		now = clock.now,
	})
	local textSubmission = TextSubmission.new({
		filter = function(text)
			return text
		end,
		now = clock.now,
	})
	local likeStatus = LikeStatus.new({ request = request, now = clock.now, wait = clock.wait })
	local deps = {
		get = function(userId)
			return registration:get(userId)
		end,
		submitText = function(...)
			return textSubmission:submit(...)
		end,
		request = request,
		findLiked = function(userId, posts)
			return likeStatus:find(userId, posts)
		end,
		now = clock.now,
		wait = clock.wait,
	}
	local likes = Likes.new(deps)
	deps.markLiked = function(userId, posts)
		likes:mark(userId, posts)
	end
	local server = {
		registration = registration,
		likes = likes,
		textSubmission = textSubmission,
		feed = Feed.new(deps),
		comments = Comments.new(deps),
		notifications = Notifications.new(deps),
		posts = Posts.new(deps),
		profiles = Profiles.new(deps),
		userLists = UserLists.new(deps),
	}

	clock.spawn(function()
		while true do
			server.feed:checkLatest()
			server.notifications:checkUnread(userIds)
			clock.wait(LATEST_CHECK_SECONDS)
		end
	end)
	clock.spawn(function()
		while true do
			clock.wait(LIKE_FLUSH_SECONDS)
			likes:flush()
		end
	end)
	return server
end

local function leave(server: any, player: any)
	for name, module in server do
		if name ~= "likes" then
			module:remove(player.UserId)
		end
	end
end

local ACTIONS = {}

local function showFeed(server: any, visitor: any, tab: string, cursor: number?)
	local result = server.feed:page(visitor.player, { tab = tab, cursor = cursor })
	if result.ok then
		visitor.posts = result.data.posts
		visitor.cursor = result.data.nextCursor
	end
end

local function randomPostId(visitor: any): number
	return visitor.posts[math.random(#visitor.posts)].id
end

function ACTIONS.moreFeed(server: any, visitor: any)
	showFeed(server, visitor, "ALL", visitor.cursor)
end

function ACTIONS.openFollowing(server: any, visitor: any)
	showFeed(server, visitor, "FOLLOWING")
	showFeed(server, visitor, "ALL")
end

function ACTIONS.like(server: any, visitor: any)
	server.likes:set(visitor.player, randomPostId(visitor), true)
end

function ACTIONS.openComments(server: any, visitor: any)
	server.comments:list(visitor.player, randomPostId(visitor))
end

function ACTIONS.createComment(server: any, visitor: any)
	server.comments:create(visitor.player, randomPostId(visitor), "예뻐요")
end

function ACTIONS.editProfile(server: any, visitor: any)
	server.userLists:decorations(visitor.player)
end

function ACTIONS.createPost(server: any, visitor: any)
	server.userLists:decorations(visitor.player)
	server.posts:create(visitor.player, { type = "TEXT_CARD", bgPreset = "MINT", caption = "오늘은 초록" })
end

function ACTIONS.openProfile(server: any, visitor: any)
	local handle = `user_{math.random(1000)}`
	local firstPage = server.profiles:get(visitor.player, handle)
	if firstPage.ok and firstPage.data.nextCursor then
		server.profiles:get(visitor.player, handle, firstPage.data.nextCursor)
	end
end

function ACTIONS.follow(server: any, visitor: any)
	server.profiles:setFollow(visitor.player, math.random(1000), true)
end

function ACTIONS.search(server: any, visitor: any)
	server.userLists:search(visitor.player, `user_{math.random(1000)}`)
end

function ACTIONS.openNotifications(server: any, visitor: any)
	local result = server.notifications:list(visitor.player)
	if result.ok then
		server.notifications:markRead(visitor.player, result.data.notifications[1].id)
	end
end

local function peakBetween(sent: { any }, from: number, to: number): number
	local peak, first = 0, 1
	for last, request in sent do
		if request.at >= to then
			break
		end
		while sent[first].at < from or sent[first].at <= request.at - WINDOW_SECONDS do
			if first == last then
				break
			end
			first += 1
		end
		if request.at >= from then
			peak = math.max(peak, last - first + 1)
		end
	end
	return peak
end

local function simulate(playerCount: number, behavior: Behavior): Load
	math.randomseed(1)
	local clock = newClock()
	local backend = newBackend(clock)
	local userIds = {}
	local server = startServer(clock, backend.request, userIds)
	local lastUserId = 0

	local function join(visitor: any)
		lastUserId += 1
		visitor.player = { UserId = lastUserId, Name = `player_{lastUserId}` }
		visitor.posts = {}
		visitor.cursor = nil
		table.insert(userIds, lastUserId)
		server.registration:ensure(visitor.player)
		server.feed:topic(visitor.player)
		showFeed(server, visitor, "ALL")
		server.profiles:get(visitor.player, `user_{visitor.player.UserId}`)
	end

	local actions = table.clone(ACTIONS)
	function actions.rejoin(_, visitor)
		leave(server, visitor.player)
		join(visitor)
	end

	for _ = 1, playerCount do
		local visitor: any = {}
		clock.spawn(function()
			join(visitor)
			for name, perMinute in behavior do
				clock.spawn(function()
					while true do
						clock.wait(-math.log(1 - math.random()) * 60 / perMinute)
						if #visitor.posts > 0 then
							actions[name](server, visitor)
						end
					end
				end)
			end
		end)
	end
	clock.run(SIMULATED_SECONDS)

	local byPath = {}
	for _, request in backend.sent do
		if request.at >= WINDOW_SECONDS then
			byPath[request.kind] = (byPath[request.kind] or 0) + 60 / (SIMULATED_SECONDS - WINDOW_SECONDS)
		end
	end
	return {
		peak = peakBetween(backend.sent, WINDOW_SECONDS, SIMULATED_SECONDS),
		joinPeak = peakBetween(backend.sent, 0, WINDOW_SECONDS),
		byPath = byPath,
	}
end

local function report(label: string, load: Load)
	print(`{label}: 가장 바쁜 60초 {load.peak}회, 동시 입장 60초 {load.joinPeak}회`)
	local kinds = {}
	for kind in load.byPath do
		table.insert(kinds, kind)
	end
	table.sort(kinds, function(a, b)
		return load.byPath[a] > load.byPath[b]
	end)
	for _, kind in kinds do
		print(string.format("  %6.1f  %s", load.byPath[kind], kind))
	end
end

local function openFeedTogether(tab: string)
	local clock = newClock()
	local backend = newBackend(clock)
	local server = startServer(clock, backend.request, {})
	for userId = 1, 100 do
		clock.spawn(function()
			local player = { UserId = userId, Name = `player_{userId}` }
			server.registration:ensure(player)
			assert(server.feed:page(player, { tab = tab }).ok)
		end)
	end
	clock.run(5)
	return backend
end

local tests = {}

tests["아무 행동도 없으면 몇 명이든 새 글과 읽지 않은 알림 확인만 분당 3회 이하씩 나간다"] = function()
	local load = simulate(MAX_PLAYERS, {})
	assert(load.peak <= 6, load.peak)
	for kind in load.byPath do
		assert(kind == "GET /api/posts/latest-id?tab=ALL" or kind == "POST /api/notifications/unread", kind)
	end
end

tests["100명이 전체 피드를 동시에 열면 피드와 좋아요 여부를 한 번씩만 요청한다"] = function()
	local backend = openFeedTogether("ALL")
	assert(backend.count("GET /api/posts?tab=ALL") == 1)
	assert(backend.count("POST /api/likes/status") == 1)
end

tests["100명이 팔로잉 피드를 열면 100번 요청한다"] = function()
	assert(openFeedTogether("FOLLOWING").count("GET /api/posts?tab=FOLLOWING") == 100)
end

tests["최대 인원이 활발하게 써도 60초에 400회를 넘지 않고 다시 재도 같다"] = function()
	local load = simulate(MAX_PLAYERS, ACTIVE)
	assert(load.peak <= REQUEST_LIMIT, load.peak)
	assert(simulate(MAX_PLAYERS, ACTIVE).peak == load.peak)
end

tests["최대 인원이 한꺼번에 들어와도 60초에 400회를 넘지 않는다"] = function()
	local load = simulate(MAX_PLAYERS, ACTIVE)
	assert(load.joinPeak <= REQUEST_LIMIT, load.joinPeak)
end

tests["활발하게 쓰면 꾸미기 조회도 요청 수에 들어간다"] = function()
	assert((simulate(MAX_PLAYERS, ACTIVE).byPath["GET /api/users/me/decorations"] or 0) > 0)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
report(`활발 {MAX_PLAYERS}명`, simulate(MAX_PLAYERS, ACTIVE))
report("보통 100명", simulate(100, NORMAL))
