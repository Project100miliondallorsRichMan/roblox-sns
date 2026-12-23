--!strict
local MAX_CAPTION_LENGTH = 150
local MAX_ID = 2 ^ 53
local BG_PRESETS = { "CORAL", "AMBER", "MINT", "SKY", "LAVENDER", "CHARCOAL" }

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Deps = {
	get: (number) -> Session?,
	readOutfit: (number) -> { [string]: any },
	submitText: (Player, any, number, (string) -> Result) -> Result,
	request: (string, string, number, { [string]: any }?) -> Result,
}

local Posts = {}
Posts.__index = Posts

local function isId(value: any): boolean
	return type(value) == "number" and value >= 1 and value <= MAX_ID and value % 1 == 0
end

local function isValid(value: any): boolean
	if type(value) ~= "table" or not (value.topicId == nil or isId(value.topicId)) then
		return false
	end
	return value.type == "OUTFIT" or (value.type == "TEXT_CARD" and table.find(BG_PRESETS, value.bgPreset) ~= nil)
end

local function runExclusive(pending: { [number]: any }, userId: number, work: () -> Result): Result
	if pending[userId] then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local current = {}
	pending[userId] = current
	local succeeded, result = pcall(work)
	if pending[userId] == current then
		pending[userId] = nil
	end
	if not succeeded then
		warn(`게시물 처리 실패: {result}`)
		return { ok = false, code = "SERVER_ERROR" }
	end
	return result
end

function Posts.new(deps: Deps)
	return setmetatable({ deps = deps, creating = {}, deleting = {} }, Posts)
end

function Posts.create(self: any, player: Player, value: any): Result
	local deps: Deps = self.deps
	local userId = player.UserId
	local session = deps.get(userId)
	if not isValid(value) or not session or not session.handle then
		return { ok = false, code = "SERVER_ERROR" }
	end

	local isOutfit = value.type == "OUTFIT"
	local function save(caption: string?): Result
		local result = deps.request("POST", "/api/posts", userId, {
			type = value.type,
			outfit = if isOutfit then deps.readOutfit(userId) else nil,
			bgPreset = if isOutfit then nil else value.bgPreset,
			caption = caption,
			topicId = value.topicId,
		})
		if result.ok then
			result.data.liked = false
		end
		return result
	end

	return runExclusive(self.creating, userId, function()
		if isOutfit and (value.caption == nil or value.caption == "") then
			return save(nil)
		end
		return deps.submitText(player, value.caption, MAX_CAPTION_LENGTH, save)
	end)
end

function Posts.delete(self: any, player: Player, postId: any): Result
	if not isId(postId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return runExclusive(self.deleting, player.UserId, function()
		return self.deps.request("DELETE", string.format("/api/posts/%d", postId), player.UserId)
	end)
end

function Posts.remove(self: any, userId: number)
	self.creating[userId] = nil
	self.deleting[userId] = nil
end

return Posts
