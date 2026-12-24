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

function Notifications.checkUnread(self: any, userIds: { number }): { [number]: boolean }?
	local deps: Deps = self.deps
	local registered = {}
	for _, userId in userIds do
		if deps.get(userId) then
			table.insert(registered, userId)
		end
	end
	if #registered == 0 then
		return nil
	end
	local result = deps.request("POST", "/api/notifications/unread", 0, { userIds = registered }, true)
	if not result.ok then
		return nil
	end
	local hasUnread = {}
	for _, userId in registered do
		hasUnread[userId] = table.find(result.data.userIds, userId) ~= nil
	end
	return hasUnread
end

function Notifications.remove(self: any, userId: number)
	self.listing[userId] = nil
	self.marking[userId] = nil
end

return Notifications
