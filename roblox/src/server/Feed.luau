--!strict
local Requests = require("./Requests")

local CACHE_SECONDS = 25
local FAILURE_CACHE_SECONDS = 2
local FIRST_PAGE_PATH = "/api/posts?tab=ALL"
local LATEST_ID_PATH = "/api/posts/latest-id?tab=ALL"
local FETCH_INTERVAL_SECONDS = 2
local POLL_SECONDS = 0.1

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Entry = { result: Result?, expiresAt: number }
type Deps = {
	get: (number) -> Session?,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
	now: () -> number,
	wait: (number) -> (),
	markLiked: (number, { any }) -> (),
}

local Feed = {}
Feed.__index = Feed

local function pathFor(value: any): string?
	if type(value) ~= "table" or not (value.cursor == nil or Requests.isId(value.cursor)) then
		return nil
	end
	local cursor = if value.cursor then string.format("&cursor=%d", value.cursor) else ""
	if value.tab == "FOLLOWING" then
		return `/api/posts?tab=FOLLOWING{cursor}`
	end
	if value.tab ~= "ALL" or not (value.topicId == nil or Requests.isId(value.topicId)) then
		return nil
	end
	local topic = if value.topicId then string.format("&topicId=%d", value.topicId) else ""
	return `/api/posts?tab=ALL{topic}{cursor}`
end

local function visiblePosts(posts: { any }, hiddenUserIds: { number }): { any }
	local visible = {}
	for _, post in posts do
		if not table.find(hiddenUserIds, post.authorId) then
			table.insert(visible, table.clone(post))
		end
	end
	return visible
end

local function fetch(deps: Deps, path: string, userId: number): Result
	local succeeded, result = pcall(deps.request, "GET", path, userId, nil, true)
	if succeeded then
		return result
	end
	warn(`피드 조회 실패: {result}`)
	return { ok = false, code = "SERVER_ERROR" }
end

local function isCached(self: any, path: string): boolean
	local entry: Entry? = self.entries[path]
	return entry ~= nil and self.deps.now() < entry.expiresAt
end

local function loadShared(self: any, path: string): Result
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
	local result = fetch(deps, path, 0)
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

function Feed.new(deps: Deps)
	return setmetatable({ deps = deps, entries = {}, allowedAt = {}, loading = {}, loadingTopic = {} }, Feed)
end

function Feed.page(self: any, player: Player, value: any): Result
	local deps: Deps, userId = self.deps, player.UserId
	local path = pathFor(value)
	if not path or not deps.get(userId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.loading, userId, function(): Result
		local isShared = value.tab == "ALL"
		if not (isShared and isCached(self, path)) and not takeTurn(self, userId) then
			return { ok = false, code = "SERVER_ERROR" }
		end
		local result = if isShared then loadShared(self, path) else fetch(deps, path, userId)
		local session = deps.get(userId)
		if not result.ok or not session then
			return { ok = false, code = result.code or "SERVER_ERROR" }
		end
		local posts = visiblePosts(result.data.posts, session.hiddenUserIds)
		deps.markLiked(userId, posts)
		return {
			ok = true,
			data = {
				posts = posts,
				nextCursor = result.data.nextCursor,
			},
		}
	end)
end

function Feed.topic(self: any, player: Player): Result
	return Requests.runExclusive(self.loadingTopic, player.UserId, function()
		return loadShared(self, "/api/topics/today")
	end)
end

function Feed.checkLatest(self: any): number?
	local result = fetch(self.deps, LATEST_ID_PATH, 0)
	if not result.ok then
		return nil
	end
	local latestId = result.data.latestId or 0
	local previousId = self.latestId or latestId
	self.latestId = math.max(previousId, latestId)
	if latestId <= previousId then
		return nil
	end
	self.entries[FIRST_PAGE_PATH] = nil
	return latestId
end

function Feed.remove(self: any, userId: number)
	self.allowedAt[userId] = nil
	self.loading[userId] = nil
	self.loadingTopic[userId] = nil
end

return Feed
