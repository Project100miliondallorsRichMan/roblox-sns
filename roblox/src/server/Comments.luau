--!strict
local Requests = require("./Requests")

local MAX_CONTENT_LENGTH = 100
local CACHE_SECONDS = 5
local FAILURE_CACHE_SECONDS = 2
local FETCH_INTERVAL_SECONDS = 1
local POLL_SECONDS = 0.1

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Entry = { result: Result?, expiresAt: number }
type Deps = {
	get: (number) -> Session?,
	submitText: (Player, any, number, (string) -> Result) -> Result,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
	now: () -> number,
	wait: (number) -> (),
}

local Comments = {}
Comments.__index = Comments

local function pathFor(postId: number): string
	return string.format("/api/posts/%d/comments", postId)
end

local function visibleComments(comments: { any }, hiddenUserIds: { number }): { any }
	local visible = {}
	for _, comment in comments do
		if not table.find(hiddenUserIds, comment.authorId) then
			table.insert(visible, comment)
		end
	end
	return visible
end

local function isCached(self: any, path: string): boolean
	local entry: Entry? = self.entries[path]
	return entry ~= nil and self.deps.now() < entry.expiresAt
end

local function loadShared(self: any, path: string, userId: number): Result
	local deps: Deps = self.deps
	if isCached(self, path) then
		local cached: Entry = self.entries[path]
		while not cached.result do
			deps.wait(POLL_SECONDS)
		end
		return cached.result :: Result
	end

	for key in self.entries do
		if not isCached(self, key) then
			self.entries[key] = nil
		end
	end
	local entry: Entry = { expiresAt = math.huge }
	self.entries[path] = entry
	local succeeded, response = pcall(deps.request, "GET", path, userId, nil, true)
	if not succeeded then
		warn(`댓글 조회 실패: {response}`)
	end
	local result: Result = if succeeded then response else { ok = false, code = "SERVER_ERROR" }
	entry.result = result
	entry.expiresAt = deps.now() + if result.ok then CACHE_SECONDS else FAILURE_CACHE_SECONDS
	return result
end

local function takeTurn(self: any, userId: number): boolean
	local deps: Deps = self.deps
	while deps.now() < (self.allowedAt[userId] or 0) do
		deps.wait(self.allowedAt[userId] - deps.now())
	end
	if not deps.get(userId) then
		return false
	end
	self.allowedAt[userId] = deps.now() + FETCH_INTERVAL_SECONDS
	return true
end

local function clearPost(self: any, postId: number)
	local prefix = pathFor(postId)
	for path in self.entries do
		if string.sub(path, 1, #prefix) == prefix then
			self.entries[path] = nil
		end
	end
end

function Comments.new(deps: Deps)
	return setmetatable({ deps = deps, entries = {}, allowedAt = {}, listing = {}, creating = {}, deleting = {} }, Comments)
end

function Comments.list(self: any, player: Player, postId: any, cursor: any): Result
	local deps: Deps, userId = self.deps, player.UserId
	if not Requests.isId(postId) or not (cursor == nil or Requests.isId(cursor)) or not deps.get(userId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local path = pathFor(postId) .. if cursor then string.format("?cursor=%d", cursor) else ""
	return Requests.runExclusive(self.listing, userId, function(): Result
		if not isCached(self, path) and not takeTurn(self, userId) then
			return { ok = false, code = "SERVER_ERROR" }
		end
		local result = loadShared(self, path, userId)
		local session = deps.get(userId)
		if not result.ok or not session then
			return { ok = false, code = result.code or "SERVER_ERROR" }
		end
		return {
			ok = true,
			data = {
				comments = visibleComments(result.data.comments, session.hiddenUserIds),
				nextCursor = result.data.nextCursor,
			},
		}
	end)
end

function Comments.create(self: any, player: Player, postId: any, content: any): Result
	local deps: Deps, userId = self.deps, player.UserId
	local session = deps.get(userId)
	if not Requests.isId(postId) or not session or not session.handle then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.creating, userId, function()
		return deps.submitText(player, content, MAX_CONTENT_LENGTH, function(text: string): Result
			local result = deps.request("POST", pathFor(postId), userId, { content = text })
			if result.ok then
				clearPost(self, postId)
			end
			return result
		end)
	end)
end

function Comments.delete(self: any, player: Player, commentId: any): Result
	local deps: Deps, userId = self.deps, player.UserId
	if not Requests.isId(commentId) or not deps.get(userId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.deleting, userId, function()
		local result = deps.request("DELETE", string.format("/api/comments/%d", commentId), userId)
		if result.ok then
			self.entries = {}
		end
		return result
	end)
end

function Comments.remove(self: any, userId: number)
	self.allowedAt[userId] = nil
	self.listing[userId] = nil
	self.creating[userId] = nil
	self.deleting[userId] = nil
end

return Comments
