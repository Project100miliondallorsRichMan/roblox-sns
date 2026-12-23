--!strict
local WINDOW_SECONDS = 60
local WAITABLE_LIMIT = 400
local HARD_LIMIT = 500
local USER_LIMIT = 60
local MAX_WAIT_SECONDS = 10
local POLL_SECONDS = 1

type Deps = { wait: (number) -> (), now: () -> number }
type Sent = { at: number, userId: number }

local Budget = {}
Budget.__index = Budget

function Budget.new(deps: Deps)
	return setmetatable({ deps = deps, sent = {} :: { Sent } }, Budget)
end

function Budget.count(self: any): number
	local oldest = self.deps.now() - WINDOW_SECONDS
	while self.sent[1] and self.sent[1].at <= oldest do
		table.remove(self.sent, 1)
	end
	return #self.sent
end

local function isUserLimited(sent: { Sent }, userId: number): boolean
	if userId == 0 then
		return false
	end
	local count = 0
	for _, request in sent do
		if request.userId == userId then
			count += 1
		end
	end
	return count >= USER_LIMIT
end

function Budget.acquire(self: any, userId: number, canWait: boolean): boolean
	local limit = if canWait then WAITABLE_LIMIT else HARD_LIMIT
	local deadline = self.deps.now() + MAX_WAIT_SECONDS
	while self:count() >= limit do
		if isUserLimited(self.sent, userId) or not canWait or self.deps.now() >= deadline then
			return false
		end
		self.deps.wait(POLL_SECONDS)
	end
	if isUserLimited(self.sent, userId) then
		return false
	end
	table.insert(self.sent, { at = self.deps.now(), userId = userId })
	return true
end

return Budget
