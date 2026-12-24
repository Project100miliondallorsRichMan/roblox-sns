--!strict
local Requests = require("./Requests")

type Result = { ok: boolean, data: any?, code: string? }
type Deps = {
	get: (number) -> any?,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
}

local Notifications = {}
Notifications.__index = Notifications

function Notifications.new(deps: Deps)
	return setmetatable({ deps = deps, listing = {}, marking = {} }, Notifications)
end

function Notifications.list(self: any, player: Player, cursor: any): Result
	local deps: Deps, userId = self.deps, player.UserId
	if not deps.get(userId) or not (cursor == nil or Requests.isId(cursor)) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local query = if cursor then string.format("?cursor=%d", cursor) else ""
	return Requests.runExclusive(self.listing, userId, function()
		return deps.request("GET", `/api/notifications{query}`, userId, nil, true)
	end)
end

function Notifications.markRead(self: any, player: Player, lastId: any): Result
	local deps: Deps, userId = self.deps, player.UserId
	if not deps.get(userId) or not Requests.isId(lastId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.marking, userId, function()
		return deps.request("POST", "/api/notifications/read", userId, { lastId = lastId })
	end)
end

function Notifications.remove(self: any, userId: number)
	self.listing[userId] = nil
	self.marking[userId] = nil
end

return Notifications
