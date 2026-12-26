--!strict
local Requests = require("./Requests")

local MAX_BIO_LENGTH = 80
local BORDERS = { "", "SILVER", "GOLD" }

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Deps = {
	get: (number) -> Session?,
	submitText: (Player, any, number, (string) -> Result, boolean?) -> Result,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
	markLiked: (number, { any }) -> (),
}

local Profiles = {}
Profiles.__index = Profiles

local function isHandle(value: any): boolean
	return type(value) == "string" and #value >= 3 and #value <= 20 and string.match(value, "^[a-z0-9_.]+$") ~= nil
end

function Profiles.new(deps: Deps)
	return setmetatable({ deps = deps, loading = {}, following = {}, bordering = {} }, Profiles)
end

function Profiles.get(self: any, player: Player, handle: any, cursor: any): Result
	if not isHandle(handle) then
		return { ok = false, code = "NOT_FOUND" }
	end
	local session: Session? = self.deps.get(player.UserId)
	if not session or not (cursor == nil or Requests.isId(cursor)) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local query = if cursor then string.format("?cursor=%d", cursor) else ""
	return Requests.runExclusive(self.loading, player.UserId, function()
		local result = self.deps.request("GET", `/api/users/{handle}{query}`, player.UserId, nil, true)
		if not result.ok then
			return result
		end
		if table.find(session.hiddenUserIds, result.data.userId) then
			return { ok = false, code = "NOT_FOUND" }
		end
		self.deps.markLiked(player.UserId, result.data.posts)
		return result
	end)
end

function Profiles.setFollow(self: any, player: Player, userId: any, following: any): Result
	local session: Session? = self.deps.get(player.UserId)
	if not session or not Requests.isId(userId) or type(following) ~= "boolean" then
		return { ok = false, code = "SERVER_ERROR" }
	end
	if following and table.find(session.hiddenUserIds, userId) then
		return { ok = false, code = "NOT_FOUND" }
	end
	return Requests.runExclusive(self.following, player.UserId, function()
		local method = if following then "PUT" else "DELETE"
		return self.deps.request(method, string.format("/api/users/%d/follow", userId), player.UserId)
	end)
end

function Profiles.setBio(self: any, player: Player, bio: any): Result
	if type(bio) == "string" and string.find(bio, "[\r\n]") then
		return { ok = false, code = "INVALID_TEXT" }
	end
	if not self.deps.get(player.UserId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return self.deps.submitText(player, bio, MAX_BIO_LENGTH, function(text: string)
		return self.deps.request("PATCH", "/api/users/me/profile", player.UserId, { bio = text })
	end, true)
end

function Profiles.setBorder(self: any, player: Player, border: any): Result
	if not self.deps.get(player.UserId) or type(border) ~= "string" or not table.find(BORDERS, border) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.bordering, player.UserId, function()
		return self.deps.request("PATCH", "/api/users/me/profile", player.UserId, { border = border })
	end)
end

function Profiles.remove(self: any, userId: number)
	self.loading[userId] = nil
	self.following[userId] = nil
	self.bordering[userId] = nil
end

return Profiles
