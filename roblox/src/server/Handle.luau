--!strict
local MIN_LENGTH = 3
local MAX_LENGTH = 20
local INTERVAL_SECONDS = 2

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Deps = {
	get: (number) -> Session?,
	filter: (string, number) -> string,
	save: (Player, string) -> Result,
	submitText: (Player, any, number, (string) -> Result) -> Result,
	now: () -> number,
}

local Handle = {}
Handle.__index = Handle

local function isValid(value: any): boolean
	return type(value) == "string"
		and #value >= MIN_LENGTH
		and #value <= MAX_LENGTH
		and string.match(value, "^[a-z0-9_.]+$") ~= nil
end

local function filterAndSave(deps: Deps, player: Player, value: string): Result
	local filtered, text = pcall(deps.filter, value, player.UserId)
	if not filtered then
		warn(`핸들 필터링 실패: {text}`)
		return { ok = false, code = "SERVER_ERROR" }
	end
	if text ~= value then
		return { ok = false, code = "TEXT_FILTERED" }
	end
	return deps.save(player, value)
end

function Handle.new(deps: Deps)
	return setmetatable({ deps = deps, allowedAt = {} :: { [number]: number } }, Handle)
end

function Handle.set(self: any, player: Player, value: any): Result
	if not isValid(value) then
		return { ok = false, code = "INVALID_HANDLE" }
	end
	local session: Session? = self.deps.get(player.UserId)
	if not session then
		return { ok = false, code = "SERVER_ERROR" }
	end
	if session.handle == value then
		return { ok = true, data = session }
	end
	if self.deps.now() < (self.allowedAt[player.UserId] or 0) then
		return { ok = false, code = "SERVER_ERROR" }
	end

	self.allowedAt[player.UserId] = math.huge
	local result = if session.handle
		then self.deps.submitText(player, value, MAX_LENGTH, function(text: string)
			return self.deps.save(player, text)
		end)
		else filterAndSave(self.deps, player, value)
	if self.allowedAt[player.UserId] then
		self.allowedAt[player.UserId] = self.deps.now() + INTERVAL_SECONDS
	end
	if result.ok then
		session.handle = value
	end
	return result
end

function Handle.remove(self: any, userId: number)
	self.allowedAt[userId] = nil
end

return Handle
