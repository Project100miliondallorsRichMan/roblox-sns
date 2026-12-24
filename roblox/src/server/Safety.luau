--!strict
local Requests = require("./Requests")

local TARGET_TYPES = { POST = true, COMMENT = true, USER = true }
local REASONS = { INAPPROPRIATE = true, HARASSMENT = true, SPAM = true, PERSONAL_INFO = true, OTHER = true }

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Deps = {
	get: (number) -> Session?,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
}

local Safety = {}
Safety.__index = Safety

local function setHidden(session: Session?, userId: number, hidden: boolean)
	if not session then
		return
	end
	local index = table.find(session.hiddenUserIds, userId)
	if hidden and not index then
		table.insert(session.hiddenUserIds, userId)
	elseif index and not hidden then
		table.remove(session.hiddenUserIds, index)
	end
end

function Safety.new(deps: Deps)
	return setmetatable({ deps = deps, blocking = {}, listing = {}, reporting = {} }, Safety)
end

function Safety.block(self: any, player: Player, userId: any, blocked: any): Result
	local deps: Deps = self.deps
	if not deps.get(player.UserId) or not Requests.isId(userId) or type(blocked) ~= "boolean" then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.blocking, player.UserId, function()
		local method = if blocked then "PUT" else "DELETE"
		local result = deps.request(method, string.format("/api/users/%d/block", userId), player.UserId)
		if result.ok then
			local hidden = table.find((result.data :: any).hiddenUserIds, userId) ~= nil
			setHidden(deps.get(player.UserId), userId, hidden)
			setHidden(deps.get(userId), player.UserId, hidden)
		end
		return result
	end)
end

function Safety.list(self: any, player: Player, cursor: any): Result
	local deps: Deps = self.deps
	if not deps.get(player.UserId) or not (cursor == nil or Requests.isId(cursor)) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.listing, player.UserId, function()
		local query = if cursor then string.format("?cursor=%d", cursor) else ""
		return deps.request("GET", "/api/users/me/blocks" .. query, player.UserId, nil, true)
	end)
end

function Safety.report(self: any, player: Player, value: any): Result
	local deps: Deps = self.deps
	if
		not deps.get(player.UserId)
		or type(value) ~= "table"
		or not TARGET_TYPES[value.targetType]
		or not Requests.isId(value.targetId)
		or not REASONS[value.reason]
	then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.reporting, player.UserId, function()
		return deps.request("POST", "/api/reports", player.UserId, {
			targetType = value.targetType,
			targetId = value.targetId,
			reason = value.reason,
		})
	end)
end

function Safety.remove(self: any, userId: number)
	self.blocking[userId] = nil
	self.listing[userId] = nil
	self.reporting[userId] = nil
end

return Safety
