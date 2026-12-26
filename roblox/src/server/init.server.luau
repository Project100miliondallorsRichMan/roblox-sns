--!strict
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Backend = require(script.Backend)
local Comments = require(script.Comments)
local Feed = require(script.Feed)
local Handle = require(script.Handle)
local LikeStatus = require(script.LikeStatus)
local Likes = require(script.Likes)
local Notifications = require(script.Notifications)
local Outfit = require(script.Outfit)
local Policy = require(script.Policy)
local Posts = require(script.Posts)
local Profiles = require(script.Profiles)
local Registration = require(script.Registration)
local Safety = require(script.Safety)
local TextSubmission = require(script.TextSubmission)
local UserLists = require(script.UserLists)

local LIKE_FLUSH_SECONDS = 5
local LATEST_CHECK_SECONDS = 25

local registration = Registration.new({
	sync = function(player: Player)
		return Backend.request("POST", "/api/users/sync", player.UserId, {
			username = player.Name,
		})
	end,
	wait = task.wait,
	now = os.clock,
})

local policies = Registration.new({
	sync = function(player: Player)
		local succeeded, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
		if not succeeded then
			warn(`정책 확인 실패: {info}`)
		end
		return { ok = succeeded, data = info }
	end,
	wait = task.wait,
	now = os.clock,
})

local function accessFor(player: Player)
	return Policy.read(if player.Parent then policies:ensure(player) else { ok = false })
end

local function filterText(text: string, userId: number): string
	return TextService:FilterStringAsync(text, userId):GetNonChatStringForBroadcastAsync()
end

local function canShareContent(player: Player): boolean
	return accessFor(player).canShareContent
end

local textSubmission = TextSubmission.new({ filter = filterText, now = os.clock })

local function submitText(
	player: Player,
	text: any,
	maxLength: number,
	save: (string) -> Backend.Result,
	allowBlank: boolean?
)
	return textSubmission:submit(player, text, maxLength, save, allowBlank)
end

local handle = Handle.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	filter = filterText,
	submitText = submitText,
	save = function(player: Player, value: string)
		return Backend.request("PATCH", "/api/users/me/profile", player.UserId, { handle = value })
	end,
	now = os.clock,
})

local posts = Posts.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	readOutfit = function(userId: number)
		return Outfit.fromDescription(Players:GetHumanoidDescriptionFromUserIdAsync(userId))
	end,
	submitText = submitText,
	request = Backend.request,
	now = os.clock,
})

local likeStatus = LikeStatus.new({
	request = Backend.request,
	now = os.clock,
	wait = task.wait,
})

local likes = Likes.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	request = Backend.request,
	findLiked = function(userId: number, viewedPosts: { any })
		return likeStatus:find(userId, viewedPosts)
	end,
	wait = task.wait,
})

local profiles = Profiles.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	submitText = submitText,
	request = Backend.request,
	markLiked = function(userId: number, viewedPosts: { any })
		likes:mark(userId, viewedPosts)
	end,
})

local userLists = UserLists.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	request = Backend.request,
	now = os.clock,
	wait = task.wait,
})

local feed = Feed.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	request = Backend.request,
	now = os.clock,
	wait = task.wait,
	markLiked = function(userId: number, viewedPosts: { any })
		likes:mark(userId, viewedPosts)
	end,
})

local comments = Comments.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	submitText = submitText,
	request = Backend.request,
	now = os.clock,
	wait = task.wait,
})

local safety = Safety.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	request = Backend.request,
})

local notifications = Notifications.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	request = Backend.request,
})

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"

local getMe = Instance.new("RemoteFunction")
getMe.Name = "GetMe"
getMe.OnServerInvoke = function(player: Player)
	local result = if player.Parent then registration:ensure(player) else { ok = false, code = "SERVER_ERROR" }
	if result.ok then
		local access = accessFor(player)
		return {
			ok = true,
			handle = result.data.handle,
			canShareContent = access.canShareContent,
			canLoadEndlessly = access.canLoadEndlessly,
		}
	end
	return { ok = false, code = result.code }
end
getMe.Parent = remotes

local setHandle = Instance.new("RemoteFunction")
setHandle.Name = "SetHandle"
setHandle.OnServerInvoke = Policy.guard(canShareContent, function(player: Player, value: any)
	local result = handle:set(player, value)
	if result.ok then
		return { ok = true, handle = result.data.handle }
	end
	return { ok = false, code = result.code }
end)
setHandle.Parent = remotes

local getTopic = Instance.new("RemoteFunction")
getTopic.Name = "GetTopic"
getTopic.OnServerInvoke = function(player: Player)
	local result = feed:topic(player)
	return { ok = result.ok, topic = if result.ok then result.data.topic else nil, code = result.code }
end
getTopic.Parent = remotes

local getFeed = Instance.new("RemoteFunction")
getFeed.Name = "GetFeed"
getFeed.OnServerInvoke = function(player: Player, value: any)
	local result = feed:page(player, value)
	local data = result.data or {}
	return { ok = result.ok, posts = data.posts, nextCursor = data.nextCursor, code = result.code }
end
getFeed.Parent = remotes

local createPost = Instance.new("RemoteFunction")
createPost.Name = "CreatePost"
createPost.OnServerInvoke = Policy.guard(canShareContent, function(player: Player, value: any)
	local result = posts:create(player, value)
	return { ok = result.ok, post = result.data, code = result.code }
end)
createPost.Parent = remotes

local deletePost = Instance.new("RemoteFunction")
deletePost.Name = "DeletePost"
deletePost.OnServerInvoke = function(player: Player, postId: any)
	local result = posts:delete(player, postId)
	return { ok = result.ok, code = result.code }
end
deletePost.Parent = remotes

local setLike = Instance.new("RemoteFunction")
setLike.Name = "SetLike"
setLike.OnServerInvoke = Policy.guard(canShareContent, function(player: Player, postId: any, liked: any)
	return likes:set(player, postId, liked)
end)
setLike.Parent = remotes

local getComments = Instance.new("RemoteFunction")
getComments.Name = "GetComments"
getComments.OnServerInvoke = function(player: Player, postId: any, cursor: any)
	local result = comments:list(player, postId, cursor)
	local data = result.data or {}
	return { ok = result.ok, comments = data.comments, nextCursor = data.nextCursor, code = result.code }
end
getComments.Parent = remotes

local createComment = Instance.new("RemoteFunction")
createComment.Name = "CreateComment"
createComment.OnServerInvoke = Policy.guard(canShareContent, function(player: Player, postId: any, content: any)
	local result = comments:create(player, postId, content)
	return { ok = result.ok, comment = result.data, code = result.code }
end)
createComment.Parent = remotes

local deleteComment = Instance.new("RemoteFunction")
deleteComment.Name = "DeleteComment"
deleteComment.OnServerInvoke = function(player: Player, commentId: any)
	local result = comments:delete(player, commentId)
	return { ok = result.ok, code = result.code }
end
deleteComment.Parent = remotes

local getProfile = Instance.new("RemoteFunction")
getProfile.Name = "GetProfile"
getProfile.OnServerInvoke = function(player: Player, targetHandle: any, cursor: any)
	local result = profiles:get(player, targetHandle, cursor)
	return { ok = result.ok, profile = result.data, code = result.code }
end
getProfile.Parent = remotes

local setFollow = Instance.new("RemoteFunction")
setFollow.Name = "SetFollow"
setFollow.OnServerInvoke = Policy.guard(canShareContent, function(player: Player, userId: any, following: any)
	local result = profiles:setFollow(player, userId, following)
	return { ok = result.ok, code = result.code }
end)
setFollow.Parent = remotes

local setBio = Instance.new("RemoteFunction")
setBio.Name = "SetBio"
setBio.OnServerInvoke = Policy.guard(canShareContent, function(player: Player, bio: any)
	local result = profiles:setBio(player, bio)
	return { ok = result.ok, bio = if result.ok then result.data.bio else nil, code = result.code }
end)
setBio.Parent = remotes

local setBorder = Instance.new("RemoteFunction")
setBorder.Name = "SetBorder"
setBorder.OnServerInvoke = Policy.guard(canShareContent, function(player: Player, border: any)
	local result = profiles:setBorder(player, border)
	return { ok = result.ok, border = if result.ok then result.data.border else nil, code = result.code }
end)
setBorder.Parent = remotes

local getDecorations = Instance.new("RemoteFunction")
getDecorations.Name = "GetDecorations"
getDecorations.OnServerInvoke = function(player: Player)
	local result = userLists:decorations(player)
	local data = result.data or {}
	return { ok = result.ok, points = data.points, decorations = data.decorations, code = result.code }
end
getDecorations.Parent = remotes

local blockUser = Instance.new("RemoteFunction")
blockUser.Name = "BlockUser"
blockUser.OnServerInvoke = function(player: Player, userId: any, blocked: any)
	local result = safety:block(player, userId, blocked)
	return { ok = result.ok, code = result.code }
end
blockUser.Parent = remotes

local getBlocks = Instance.new("RemoteFunction")
getBlocks.Name = "GetBlocks"
getBlocks.OnServerInvoke = function(player: Player, cursor: any)
	local result = safety:list(player, cursor)
	local data = result.data or {}
	return { ok = result.ok, users = data.users, nextCursor = data.nextCursor, code = result.code }
end
getBlocks.Parent = remotes

local report = Instance.new("RemoteFunction")
report.Name = "Report"
report.OnServerInvoke = function(player: Player, value: any)
	local result = safety:report(player, value)
	return { ok = result.ok, code = result.code }
end
report.Parent = remotes

local getNotifications = Instance.new("RemoteFunction")
getNotifications.Name = "GetNotifications"
getNotifications.OnServerInvoke = function(player: Player, cursor: any)
	local result = notifications:list(player, cursor)
	local data = result.data or {}
	return { ok = result.ok, notifications = data.notifications, nextCursor = data.nextCursor, code = result.code }
end
getNotifications.Parent = remotes

local readNotifications = Instance.new("RemoteFunction")
readNotifications.Name = "ReadNotifications"
readNotifications.OnServerInvoke = function(player: Player, lastId: any)
	local result = notifications:markRead(player, lastId)
	return { ok = result.ok, code = result.code }
end
readNotifications.Parent = remotes

local newPosts = Instance.new("RemoteEvent")
newPosts.Name = "NewPosts"
newPosts.Parent = remotes

local unreadNotifications = Instance.new("RemoteEvent")
unreadNotifications.Name = "UnreadNotifications"
unreadNotifications.Parent = remotes

for name, load in {
	SearchUsers = userLists.search,
	GetFollowers = userLists.followers,
	GetFollowing = userLists.following,
} do
	local remote = Instance.new("RemoteFunction")
	remote.Name = name
	remote.OnServerInvoke = function(player: Player, value: any, cursor: any)
		local result = load(userLists, player, value, cursor)
		local data = result.data or {}
		return { ok = result.ok, users = data.users, nextCursor = data.nextCursor, code = result.code }
	end
	remote.Parent = remotes
end
remotes.Parent = ReplicatedStorage

local function sendUnread()
	local userIds = {}
	for _, player in Players:GetPlayers() do
		table.insert(userIds, player.UserId)
	end
	for userId, hasUnread in notifications:checkUnread(userIds) or {} do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			unreadNotifications:FireClient(player, hasUnread)
		end
	end
end

local function onPlayerAdded(player: Player)
	task.spawn(policies.ensure, policies, player)
	registration:ensure(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player: Player)
	registration:remove(player.UserId)
	policies:remove(player.UserId)
	handle:remove(player.UserId)
	textSubmission:remove(player.UserId)
	posts:remove(player.UserId)
	profiles:remove(player.UserId)
	userLists:remove(player.UserId)
	feed:remove(player.UserId)
	comments:remove(player.UserId)
	safety:remove(player.UserId)
	notifications:remove(player.UserId)
end)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

game:BindToClose(function()
	likes:close()
end)
task.spawn(function()
	while true do
		local latestId = feed:checkLatest()
		if latestId then
			newPosts:FireAllClients(latestId)
		end
		sendUnread()
		task.wait(LATEST_CHECK_SECONDS)
	end
end)
while true do
	task.wait(LIKE_FLUSH_SECONDS)
	likes:flush()
end
