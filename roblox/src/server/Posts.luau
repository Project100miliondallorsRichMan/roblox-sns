--!strict
local Requests = require("./Requests")

local MAX_CAPTION_LENGTH = 150
local OUTFIT_INTERVAL_SECONDS = 10
local BG_PRESETS = { "CORAL", "AMBER", "MINT", "SKY", "LAVENDER", "CHARCOAL", "SUNSET", "NIGHT" }

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Deps = {
	get: (number) -> Session?,
	readOutfit: (number) -> { [string]: any },
	submitText: (Player, any, number, (string) -> Result) -> Result,
	request: (string, string, number, { [string]: any }?) -> Result,
	now: () -> number,
}

local Posts = {}
Posts.__index = Posts

local function isValid(value: any): boolean
	if type(value) ~= "table" or not (value.topicId == nil or Requests.isId(value.topicId)) then
		return false
	end
	return value.type == "OUTFIT" or (value.type == "TEXT_CARD" and table.find(BG_PRESETS, value.bgPreset) ~= nil)
end

function Posts.new(deps: Deps)
	return setmetatable({ deps = deps, creating = {}, deleting = {}, allowedAt = {} }, Posts)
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

	return Requests.runExclusive(self.creating, userId, function()
		if isOutfit and (value.caption == nil or value.caption == "") then
			if deps.now() < (self.allowedAt[userId] or 0) then
				return { ok = false, code = "TEXT_COOLDOWN" }
			end
			local result = save(nil)
			if result.ok and deps.get(userId) then
				self.allowedAt[userId] = deps.now() + OUTFIT_INTERVAL_SECONDS
			end
			return result
		end
		return deps.submitText(player, value.caption, MAX_CAPTION_LENGTH, save)
	end)
end

function Posts.delete(self: any, player: Player, postId: any): Result
	if not Requests.isId(postId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return Requests.runExclusive(self.deleting, player.UserId, function()
		return self.deps.request("DELETE", string.format("/api/posts/%d", postId), player.UserId)
	end)
end

function Posts.remove(self: any, userId: number)
	self.creating[userId] = nil
	self.deleting[userId] = nil
	self.allowedAt[userId] = nil
end

return Posts
