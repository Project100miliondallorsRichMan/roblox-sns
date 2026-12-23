--!strict
local Requests = require("./Requests")

local MAX_PENDING_PER_USER = 100
local BATCH_SIZE = 1000
local MAX_CLOSE_FLUSHES = 3
local POLL_SECONDS = 0.1

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Like = { userId: number, postId: number, liked: boolean }
type Deps = {
	get: (number) -> Session?,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
	wait: (number) -> (),
}

local Likes = {}
Likes.__index = Likes

local function countOf(likedByPost: { [number]: boolean }): number
	local count = 0
	for _ in likedByPost do
		count += 1
	end
	return count
end

local function splitIntoBatches(pending: { [number]: { [number]: boolean } }): { { Like } }
	local batches: { { Like } } = {}
	for userId, likedByPost in pending do
		for postId, liked in likedByPost do
			local batch = batches[#batches]
			if not batch or #batch == BATCH_SIZE then
				batch = {}
				table.insert(batches, batch)
			end
			table.insert(batch, { userId = userId, postId = postId, liked = liked })
		end
	end
	return batches
end

local function send(deps: Deps, batch: { Like }): boolean
	local succeeded, result = pcall(deps.request, "POST", "/api/likes/batch", 0, { likes = batch })
	if not succeeded then
		warn(`좋아요 전송 실패: {result}`)
		return false
	end
	return result.ok
end

local function removeSent(pending: { [number]: { [number]: boolean } }, batch: { Like })
	for _, like in batch do
		local likedByPost = pending[like.userId]
		if likedByPost[like.postId] == like.liked then
			likedByPost[like.postId] = nil
		end
		if next(likedByPost) == nil then
			pending[like.userId] = nil
		end
	end
end

local function fetchLiked(deps: Deps, userId: number, posts: { any }): { [number]: boolean }
	local items = {}
	for _, post in posts do
		table.insert(items, { userId = userId, postId = post.id })
	end
	local likedByPost = {}
	local succeeded, result = pcall(deps.request, "POST", "/api/likes/status", 0, { items = items }, true)
	if not succeeded then
		warn(`좋아요 조회 실패: {result}`)
	elseif result.ok then
		for _, like in result.data.liked do
			likedByPost[like.postId] = true
		end
	end
	return likedByPost
end

function Likes.new(deps: Deps)
	return setmetatable({ deps = deps, pending = {}, flushing = false }, Likes)
end

function Likes.set(self: any, player: Player, postId: any, liked: any): Result
	local userId = player.UserId
	if not Requests.isId(postId) or type(liked) ~= "boolean" or not self.deps.get(userId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local likedByPost = self.pending[userId] or {}
	if likedByPost[postId] == nil and countOf(likedByPost) >= MAX_PENDING_PER_USER then
		return { ok = false, code = "SERVER_ERROR" }
	end
	likedByPost[postId] = liked
	self.pending[userId] = likedByPost
	return { ok = true }
end

function Likes.mark(self: any, userId: number, posts: { any })
	if #posts == 0 then
		return
	end
	local pendingBefore = table.clone(self.pending[userId] or {})
	local likedByPost = fetchLiked(self.deps, userId, posts)
	local pendingNow = self.pending[userId] or {}
	for _, source in { pendingBefore, pendingNow } do
		for postId, liked in source do
			likedByPost[postId] = liked
		end
	end
	for _, post in posts do
		post.liked = likedByPost[post.id] == true
	end
end

function Likes.flush(self: any): boolean
	if self.flushing then
		return false
	end
	self.flushing = true
	for _, batch in splitIntoBatches(self.pending) do
		if not send(self.deps, batch) then
			break
		end
		removeSent(self.pending, batch)
	end
	self.flushing = false
	return next(self.pending) == nil
end

function Likes.close(self: any)
	while self.flushing do
		self.deps.wait(POLL_SECONDS)
	end
	for _ = 1, MAX_CLOSE_FLUSHES do
		if self:flush() then
			return
		end
	end
end

return Likes
