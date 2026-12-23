--!strict

local COLLECT_SECONDS = 0.1
local INTERVAL_SECONDS = 1
local MAX_ITEMS = 1000

type Result = { ok: boolean, data: any?, code: string? }
type Batch = { items: { { userId: number, postId: number } }, liked: { [string]: boolean }? }
type Deps = {
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
	now: () -> number,
	wait: (number) -> (),
}

local LikeStatus = {}
LikeStatus.__index = LikeStatus

local function keyFor(userId: number, postId: number): string
	return string.format("%d:%d", userId, postId)
end

local function fetch(deps: Deps, batch: Batch): { [string]: boolean }
	local liked = {}
	local succeeded, problem = pcall(function()
		local result = deps.request("POST", "/api/likes/status", 0, { items = batch.items }, true)
		for _, item in if result.ok then result.data.liked else {} do
			liked[keyFor(item.userId, item.postId)] = true
		end
	end)
	if not succeeded then
		warn(`좋아요 여부 조회 실패: {problem}`)
	end
	return liked
end

local function send(self: any, batch: Batch)
	local deps: Deps = self.deps
	local sendAt = math.max(deps.now() + COLLECT_SECONDS, self.nextSendAt)
	self.nextSendAt = sendAt + INTERVAL_SECONDS
	while deps.now() < sendAt do
		deps.wait(sendAt - deps.now())
	end
	if self.batch == batch then
		self.batch = nil
	end
	batch.liked = fetch(deps, batch)
end

function LikeStatus.new(deps: Deps)
	return setmetatable({ deps = deps, batch = nil :: Batch?, nextSendAt = 0 }, LikeStatus)
end

function LikeStatus.find(self: any, userId: number, posts: { any }): { [number]: boolean }
	local batch: Batch? = self.batch
	local isNew = not batch or #batch.items + #posts > MAX_ITEMS
	local current: Batch = if isNew then { items = {} } else batch :: Batch
	self.batch = current
	for _, post in posts do
		table.insert(current.items, { userId = userId, postId = post.id })
	end
	if isNew then
		send(self, current)
	end
	while not current.liked do
		self.deps.wait(COLLECT_SECONDS)
	end
	local likedByPost = {}
	for _, post in posts do
		likedByPost[post.id] = (current.liked :: { [string]: boolean })[keyFor(userId, post.id)]
	end
	return likedByPost
end

return LikeStatus
