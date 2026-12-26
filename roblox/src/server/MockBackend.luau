--!strict
local EXAMPLE_POST_ID = 101
local EXAMPLE_COMMENT_ID = 55
local EXAMPLE_NOTIFICATION_ID = 88
local EXAMPLE_USER_ID = 123
local EXAMPLE_HANDLE = "minsu_01"

type Result = { ok: boolean, data: any?, code: string? }

local MockBackend = {}

local function createPost(userId: number, body: { [string]: any })
	return {
		id = EXAMPLE_POST_ID,
		authorId = userId,
		authorHandle = EXAMPLE_HANDLE,
		type = body.type,
		outfit = body.outfit,
		bgPreset = body.bgPreset,
		caption = body.caption,
		topicId = body.topicId,
		likeCount = 0,
		commentCount = 0,
		createdAt = os.time(),
	}
end

local function createComment(userId: number, content: string)
	return {
		id = EXAMPLE_COMMENT_ID,
		authorId = userId,
		authorHandle = EXAMPLE_HANDLE,
		content = content,
		createdAt = os.time(),
	}
end

local function createNotification()
	return {
		id = EXAMPLE_NOTIFICATION_ID,
		type = "LIKE",
		actorId = EXAMPLE_USER_ID,
		actorHandle = EXAMPLE_HANDLE,
		postId = EXAMPLE_POST_ID,
		postCaption = "오늘은 초록",
		read = false,
		createdAt = os.time(),
	}
end

local function createProfile(handle: string)
	return {
		userId = EXAMPLE_USER_ID,
		handle = handle,
		bio = "코디 기록장",
		postCount = 0,
		followerCount = 30,
		followingCount = 5,
		isFollowing = false,
		posts = {},
		nextCursor = nil,
	}
end

local function createDecorations()
	return {
		points = 51,
		decorations = {
			{ type = "BACKGROUND", name = "SUNSET", requiredPoints = 50 },
			{ type = "BORDER", name = "SILVER", requiredPoints = 100 },
			{ type = "BACKGROUND", name = "NIGHT", requiredPoints = 200 },
			{ type = "BORDER", name = "GOLD", requiredPoints = 300 },
		},
	}
end

function MockBackend.respond(method: string, path: string, userId: number, body: { [string]: any }?): Result
	local route = `{method} {string.split(path, "?")[1]}`
	if route == "POST /api/users/sync" then
		return { ok = true, data = { handle = nil, hiddenUserIds = {} } }
	end
	if route == "PATCH /api/users/me/profile" and body then
		return { ok = true, data = { handle = body.handle, bio = body.bio, border = body.border } }
	end
	if route == "GET /api/users/me/decorations" then
		return { ok = true, data = createDecorations() }
	end
	if route == "POST /api/posts" and body then
		return { ok = true, data = createPost(userId, body) }
	end
	if route == "GET /api/posts" then
		local example = { type = "TEXT_CARD", bgPreset = "MINT", caption = "오늘은 초록", topicId = 7 }
		return { ok = true, data = { posts = { createPost(EXAMPLE_USER_ID, example) } } }
	end
	if route == "GET /api/posts/latest-id" then
		return { ok = true, data = { latestId = EXAMPLE_POST_ID } }
	end
	if route == "GET /api/notifications" then
		return { ok = true, data = { notifications = { createNotification() } } }
	end
	if route == "POST /api/notifications/unread" and body then
		return { ok = true, data = { userIds = body.userIds } }
	end
	if string.match(route, "^GET /api/posts/%d+/comments$") then
		return { ok = true, data = { comments = { createComment(EXAMPLE_USER_ID, "예뻐요") } } }
	end
	if string.match(route, "^POST /api/posts/%d+/comments$") and body then
		return { ok = true, data = createComment(userId, body.content) }
	end
	if route == "GET /api/topics/today" then
		return { ok = true, data = { topic = { id = 7, title = "초록색 코디" } } }
	end
	if route == "POST /api/likes/status" then
		return { ok = true, data = { liked = {} } }
	end
	if
		route == "POST /api/likes/batch"
		or route == "POST /api/reports"
		or route == "POST /api/notifications/read"
		or string.match(route, "^DELETE /api/posts/%d+$")
		or string.match(route, "^DELETE /api/comments/%d+$")
		or string.match(route, "^PUT /api/users/%d+/follow$")
		or string.match(route, "^DELETE /api/users/%d+/follow$")
	then
		return { ok = true, data = {} }
	end
	local blockedId = string.match(route, "^PUT /api/users/(%d+)/block$")
	if blockedId then
		return { ok = true, data = { hiddenUserIds = { tonumber(blockedId) } } }
	end
	if string.match(route, "^DELETE /api/users/%d+/block$") then
		return { ok = true, data = { hiddenUserIds = {} } }
	end
	if
		route == "GET /api/users"
		or route == "GET /api/users/me/blocks"
		or string.match(route, "^GET /api/users/%d+/followers$")
		or string.match(route, "^GET /api/users/%d+/following$")
	then
		return { ok = true, data = { users = { { userId = EXAMPLE_USER_ID, handle = EXAMPLE_HANDLE } } } }
	end
	local handle = string.match(route, "^GET /api/users/([a-z0-9_.]+)$")
	if handle then
		return { ok = true, data = createProfile(handle) }
	end
	return { ok = false, code = "SERVER_ERROR" }
end

return MockBackend
