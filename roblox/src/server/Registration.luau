--!strict
local RETRY_WAITS = { 2, 4 }
local RETRY_AFTER_FAILURE_SECONDS = 10
local POLL_SECONDS = 0.1

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Entry = { pending: boolean, session: Session?, failedAt: number? }
type Deps = { sync: (Player) -> Result, wait: (number) -> (), now: () -> number }

local Registration = {}
Registration.__index = Registration

function Registration.new(deps: Deps)
	return setmetatable({ deps = deps, entries = {} :: { [number]: Entry } }, Registration)
end

function Registration.ensure(self: any, player: Player): Result
	local entry: Entry = self.entries[player.UserId]
	if not entry then
		entry = { pending = false }
		self.entries[player.UserId] = entry
	end
	while entry.pending do
		self.deps.wait(POLL_SECONDS)
	end
	if entry.session then
		return { ok = true, data = entry.session }
	end
	if entry.failedAt and self.deps.now() - entry.failedAt < RETRY_AFTER_FAILURE_SECONDS then
		return { ok = false, code = "SERVER_ERROR" }
	end

	entry.pending = true
	local result: Result = self.deps.sync(player)
	for _, seconds in RETRY_WAITS do
		if not result.ok then
			self.deps.wait(seconds)
			result = if self.entries[player.UserId] == entry then self.deps.sync(player) else result
		end
	end
	entry.pending = false

	if result.ok then
		entry.session = result.data
		return result
	end
	entry.failedAt = self.deps.now()
	return { ok = false, code = "SERVER_ERROR" }
end

function Registration.get(self: any, userId: number): Session?
	local entry = self.entries[userId]
	return entry and entry.session
end

function Registration.remove(self: any, userId: number)
	self.entries[userId] = nil
end

return Registration
