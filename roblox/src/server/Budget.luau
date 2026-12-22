--!strict
local WINDOW_SECONDS = 60
local WAITABLE_LIMIT = 400
local HARD_LIMIT = 500
local MAX_WAIT_SECONDS = 10
local POLL_SECONDS = 1

type Deps = { wait: (number) -> (), now: () -> number }

local Budget = {}
Budget.__index = Budget

function Budget.new(deps: Deps)
	return setmetatable({ deps = deps, sentAt = {} :: { number } }, Budget)
end

function Budget.count(self: any): number
	local oldest = self.deps.now() - WINDOW_SECONDS
	while self.sentAt[1] and self.sentAt[1] <= oldest do
		table.remove(self.sentAt, 1)
	end
	return #self.sentAt
end

function Budget.acquire(self: any, canWait: boolean): boolean
	local limit = if canWait then WAITABLE_LIMIT else HARD_LIMIT
	local deadline = self.deps.now() + MAX_WAIT_SECONDS
	while self:count() >= limit do
		if not canWait or self.deps.now() >= deadline then
			return false
		end
		self.deps.wait(POLL_SECONDS)
	end
	table.insert(self.sentAt, self.deps.now())
	return true
end

return Budget
