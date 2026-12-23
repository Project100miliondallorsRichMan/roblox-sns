--!strict
local COOLDOWN_SECONDS = 60

type Result = { ok: boolean, data: any?, code: string? }
type Save = (string) -> Result
type Deps = {
	filter: (string, number) -> string,
	now: () -> number,
}

local TextSubmission = {}
TextSubmission.__index = TextSubmission

local function isValid(text: any, maxLength: number, allowBlank: boolean?): boolean
	if type(text) ~= "string" or not (allowBlank or string.find(text, "%S")) then
		return false
	end
	local length = utf8.len(text)
	return length ~= nil and length <= maxLength
end

local function filterAndSave(deps: Deps, userId: number, text: string, save: Save): Result
	local filtered, filteredText = true, text
	if text ~= "" then
		filtered, filteredText = pcall(deps.filter, text, userId)
	end
	if not filtered then
		warn(`글 필터링 실패: {filteredText}`)
		return { ok = false, code = "SERVER_ERROR" }
	end
	if filteredText ~= text then
		return { ok = false, code = "TEXT_FILTERED" }
	end
	local saved, result = pcall(save, text)
	if not saved then
		warn(`글 저장 실패: {result}`)
		return { ok = false, code = "SERVER_ERROR" }
	end
	return result
end

function TextSubmission.new(deps: Deps)
	return setmetatable({
		deps = deps,
		pending = {} :: { [number]: any },
		allowedAt = {} :: { [number]: number },
	}, TextSubmission)
end

function TextSubmission.submit(
	self: any,
	player: Player,
	text: any,
	maxLength: number,
	save: Save,
	allowBlank: boolean?
): Result
	local userId = player.UserId
	if not isValid(text, maxLength, allowBlank) then
		return { ok = false, code = "INVALID_TEXT" }
	end
	if self.pending[userId] then
		return { ok = false, code = "SERVER_ERROR" }
	end
	if self.deps.now() < (self.allowedAt[userId] or 0) then
		return { ok = false, code = "TEXT_COOLDOWN" }
	end

	local request = {}
	self.pending[userId] = request
	local result = filterAndSave(self.deps, userId, text, save)
	if self.pending[userId] == request then
		self.pending[userId] = nil
		if result.ok then
			self.allowedAt[userId] = self.deps.now() + COOLDOWN_SECONDS
		end
	end
	return result
end

function TextSubmission.remove(self: any, userId: number)
	self.pending[userId] = nil
	self.allowedAt[userId] = nil
end

return TextSubmission
