--!strict
local MAX_BIO_LENGTH = 80

type Result = { ok: boolean, data: any?, code: string? }
type Session = { handle: string?, hiddenUserIds: { number } }
type Deps = {
	get: (number) -> Session?,
	submitText: (Player, any, number, (string) -> Result, boolean?) -> Result,
	request: (string, string, number, { [string]: any }?, boolean?) -> Result,
}

local Profiles = {}
Profiles.__index = Profiles

function Profiles.new(deps: Deps)
	return setmetatable({ deps = deps }, Profiles)
end

function Profiles.setBio(self: any, player: Player, bio: any): Result
	if type(bio) == "string" and string.find(bio, "[\r\n]") then
		return { ok = false, code = "INVALID_TEXT" }
	end
	if not self.deps.get(player.UserId) then
		return { ok = false, code = "SERVER_ERROR" }
	end
	return self.deps.submitText(player, bio, MAX_BIO_LENGTH, function(text: string)
		return self.deps.request("PATCH", "/api/users/me/profile", player.UserId, { bio = text })
	end, true)
end

return Profiles
