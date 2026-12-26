local MockBackend = require("../src/server/MockBackend")

local USER_ID = 7

local function expectData(method, path, body)
	local result = MockBackend.respond(method, path, USER_ID, body)
	assert(result.ok == true and type(result.data) == "table", `{method} {path}: {result.code}`)
	return result.data
end

local function expectFields(actual, expected)
	for key, value in expected do
		assert(actual[key] == value, `{key}: {actual[key]}`)
	end
end

local tests = {}

tests["접속할 때마다 핸들이 없고 숨길 유저가 비어 있다"] = function()
	local first = expectData("POST", "/api/users/sync", { username = "blox_minsu" })
	assert(first.handle == nil and #first.hiddenUserIds == 0)
	first.handle = "minsu_01"
	table.insert(first.hiddenUserIds, 3)
	local second = expectData("POST", "/api/users/sync", { username = "blox_minsu" })
	assert(second.handle == nil and #second.hiddenUserIds == 0)
end

tests["프로필 수정은 보낸 핸들과 소개글을 돌려준다"] = function()
	assert(expectData("PATCH", "/api/users/me/profile", { handle = "new_name" }).handle == "new_name")
	assert(expectData("PATCH", "/api/users/me/profile", { bio = "새 소개글" }).bio == "새 소개글")
end

tests["꾸미기 목록은 점수와 해금 목록을, 테두리 수정은 보낸 테두리를 돌려준다"] = function()
	local data = expectData("GET", "/api/users/me/decorations")
	assert(data.points == 51 and #data.decorations == 4)
	expectFields(data.decorations[1], { type = "BACKGROUND", name = "SUNSET", requiredPoints = 50 })
	expectFields(data.decorations[4], { type = "BORDER", name = "GOLD", requiredPoints = 300 })
	for _, border in { "SILVER", "" } do
		assert(expectData("PATCH", "/api/users/me/profile", { border = border }).border == border)
	end
end

tests["텍스트 카드 작성은 보낸 값과 새 게시물 값을 돌려준다"] = function()
	local body = { type = "TEXT_CARD", bgPreset = "MINT", caption = "오늘은 초록", topicId = 7 }
	local post = expectData("POST", "/api/posts", body)
	expectFields(post, body)
	expectFields(post, { authorId = USER_ID, likeCount = 0, commentCount = 0 })
	assert(post.outfit == nil)
	assert(type(post.id) == "number" and type(post.createdAt) == "number")
	assert(type(post.authorHandle) == "string")
end

tests["피드와 오늘의 주제는 약속한 형식의 예시를 돌려준다"] = function()
	for _, path in { "/api/posts?tab=ALL&topicId=7&cursor=92", "/api/posts?tab=FOLLOWING" } do
		local data = expectData("GET", path)
		assert(#data.posts == 1 and data.nextCursor == nil, path)
		expectFields(data.posts[1], { authorId = 123, type = "TEXT_CARD", bgPreset = "MINT", topicId = 7 })
	end
	expectFields(expectData("GET", "/api/topics/today").topic, { id = 7, title = "초록색 코디" })
end

tests["댓글 조회는 다른 유저의 예시를, 작성은 보낸 글과 요청 유저를 돌려준다"] = function()
	local data = expectData("GET", "/api/posts/101/comments?cursor=60")
	assert(#data.comments == 1 and data.nextCursor == nil)
	assert(data.comments[1].authorId ~= USER_ID)
	local created = expectData("POST", "/api/posts/101/comments", { content = "멋져요" })
	expectFields(created, { authorId = USER_ID, content = "멋져요" })
	for _, comment in { data.comments[1], created } do
		assert(type(comment.id) == "number" and type(comment.createdAt) == "number")
		assert(type(comment.authorHandle) == "string" and type(comment.content) == "string")
	end
end

tests["프로필은 경로의 핸들과 형식의 모든 필드를 가진다"] = function()
	local profile = expectData("GET", "/api/users/some.user_2?limit=12")
	assert(profile.handle == "some.user_2" and profile.nextCursor == nil)
	local types = {
		userId = "number",
		bio = "string",
		postCount = "number",
		followerCount = "number",
		followingCount = "number",
		isFollowing = "boolean",
		posts = "table",
	}
	for key, expected in types do
		assert(type(profile[key]) == expected, `{key}: {type(profile[key])}`)
	end
end

tests["검색과 팔로우 목록은 userId와 handle을 가진 유저를 돌려준다"] = function()
	for _, path in { "/api/users?query=min", "/api/users/7/followers?cursor=5", "/api/users/7/following" } do
		local data = expectData("GET", path)
		assert(#data.users == 1 and data.nextCursor == nil, path)
		assert(type(data.users[1].userId) == "number" and type(data.users[1].handle) == "string", path)
	end
end

tests["차단 목록은 userId와 handle을 가진 유저를 돌려준다"] = function()
	for _, path in { "/api/users/me/blocks", "/api/users/me/blocks?cursor=5" } do
		local data = expectData("GET", path)
		assert(#data.users == 1 and data.nextCursor == nil, path)
		expectFields(data.users[1], { userId = 123, handle = "minsu_01" })
	end
end

tests["차단은 상대가 든 목록을, 해제는 빈 목록을 돌려준다"] = function()
	local blocked = expectData("PUT", "/api/users/123/block").hiddenUserIds
	assert(#blocked == 1 and blocked[1] == 123)
	assert(#expectData("DELETE", "/api/users/123/block").hiddenUserIds == 0)
end

tests["좋아요 조회는 좋아요한 글이 없는 목록을 돌려준다"] = function()
	local data = expectData("POST", "/api/likes/status", { items = { { userId = USER_ID, postId = 101 } } })
	assert(type(data.liked) == "table" and #data.liked == 0)
end

tests["알림은 약속한 형식의 예시를, 최근 글 번호는 늘 같은 값을 돌려준다"] = function()
	local data = expectData("GET", "/api/notifications?cursor=90")
	assert(#data.notifications == 1 and data.nextCursor == nil)
	expectFields(data.notifications[1], { id = 88, type = "LIKE", actorId = 123, postId = 101, read = false })
	assert(type(data.notifications[1].actorHandle) == "string" and type(data.notifications[1].createdAt) == "number")
	expectFields(expectData("GET", "/api/posts/latest-id?tab=ALL"), { latestId = 101 })
end

tests["삭제와 팔로우와 좋아요 전송과 신고와 알림 읽음만 빈 값으로 성공하고 모르는 경로는 실패한다"] = function()
	for _, request in {
		{ "DELETE", "/api/posts/101" },
		{ "DELETE", "/api/comments/55" },
		{ "PUT", "/api/users/123/follow" },
		{ "DELETE", "/api/users/123/follow" },
		{ "POST", "/api/likes/batch" },
		{ "POST", "/api/reports" },
		{ "POST", "/api/notifications/read" },
	} do
		assert(next(expectData(request[1], request[2])) == nil)
	end
	for _, request in {
		{ "GET", "/api/unknown" },
		{ "GET", "/api/users/sync/follow" },
		{ "POST", "/api/posts/abc/comments" },
		{ "POST", "/api/users/123/follow" },
		{ "PUT", "/api/users/abc/block" },
		{ "DELETE", "/api/posts/abc" },
	} do
		local result = MockBackend.respond(request[1], request[2], USER_ID, {})
		assert(result.ok == false and result.code == "SERVER_ERROR", `{request[1]} {request[2]}`)
	end
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
