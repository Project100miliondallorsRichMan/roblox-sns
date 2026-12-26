--!strict
local Requests = require("./Requests")

local CACHE_SECONDS = 10
local FETCH_INTERVAL_SECONDS = 2
local POLL_SECONDS = 0.1
local MAX_QUERY_LENGTH = 20

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Entry = { result: Result?, expiresAt: number }
type Viewer = { entries: { [string]: Entry }, allowedAt: { [string]: number } }
type Deps = {
	get: (number) -> Session?,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
	now: () -> number,
	wait: (number) -> (),
}

local UserLists = {}
UserLists.__index = UserLists

local function normalizeQuery(query: any): string?
	if type(query) ~= "string" then
		return nil
	end
	local text = string.lower((string.gsub(query, "^@", "")))
	return if #text <= MAX_QUERY_LENGTH and string.match(text, "^[a-z0-9_.]+$") then text else nil
end

local function accessError(session: Session?, targetId: number?): string?
	if not session then
		return "SERVER_ERROR"
	end
	return if targetId and table.find(session.hiddenUserIds, targetId) then "NOT_FOUND" else nil
end

local function withoutHidden(data: any, hiddenUserIds: { number })
	if not data.users then
		return data
	end
	local users = {}
	for _, user in data.users do
		if not table.find(hiddenUserIds, user.userId) then
			table.insert(users, user)
		end
	end
	return { users = users, nextCursor = data.nextCursor }
end

local function fetch(deps: Deps, viewer: Viewer, userId: number, kind: string, path: string): Result
	local startedAt = deps.now()
	if startedAt < (viewer.allowedAt[kind] or 0) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	viewer.allowedAt[kind] = startedAt + FETCH_INTERVAL_SECONDS
	for key, entry in viewer.entries do
		if entry.expiresAt <= startedAt then
			viewer.entries[key] = nil
		end
	end

	local entry: Entry = { expiresAt = math.huge }
	viewer.entries[path] = entry
	local succeeded, response = pcall(deps.request, "GET", path, userId, nil, true)
	if not succeeded then
		warn(`유저 목록 조회 실패: {response}`)
	end
	local result: Result = if succeeded then response else { ok = false, code = "SERVER_ERROR" }
	entry.result = result
	entry.expiresAt = if result.ok then deps.now() + CACHE_SECONDS else 0
	return result
end

local function load(self: any, player: Player, kind: string, path: string, targetId: number?): Result
	local deps: Deps, userId = self.deps, player.UserId
	local code = accessError(deps.get(userId), targetId)
	if code then
		return { ok = false, code = code }
	end
	local viewer: Viewer = self.viewers[userId] or { entries = {}, allowedAt = {} }
	self.viewers[userId] = viewer

	local entry = viewer.entries[path]
	local result: Result?
	if entry and deps.now() < entry.expiresAt then
		while not entry.result do
			deps.wait(POLL_SECONDS)
		end
		result = entry.result
	else
		result = fetch(deps, viewer, userId, kind, path)
	end

	local session = deps.get(userId)
	code = accessError(session, targetId)
	if code or not result or not result.ok then
		return { ok = false, code = code or (result and result.code) }
	end
	return { ok = true, data = withoutHidden(result.data, (session :: Session).hiddenUserIds) }
end

local function loadFollows(self: any, player: Player, userId: any, cursor: any, kind: string): Result
	if not Requests.isId(userId) or not (cursor == nil or Requests.isId(cursor)) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local query = if cursor then string.format("?cursor=%d", cursor) else ""
	return load(self, player, kind, string.format("/api/users/%d/%s%s", userId, kind, query), userId)
end

function UserLists.new(deps: Deps)
	return setmetatable({ deps = deps, viewers = {} :: { [number]: Viewer } }, UserLists)
end

function UserLists.search(self: any, player: Player, query: any): Result
	local text = normalizeQuery(query)
	if not text then
		return { ok = true, data = { users = {} } }
	end
	return load(self, player, "search", `/api/users?query={text}`)
end

function UserLists.followers(self: any, player: Player, userId: any, cursor: any): Result
	return loadFollows(self, player, userId, cursor, "followers")
end

function UserLists.following(self: any, player: Player, userId: any, cursor: any): Result
	return loadFollows(self, player, userId, cursor, "following")
end

function UserLists.decorations(self: any, player: Player): Result
	return load(self, player, "decorations", "/api/users/me/decorations", nil)
end

function UserLists.remove(self: any, userId: number)
	self.viewers[userId] = nil
end

return UserLists
