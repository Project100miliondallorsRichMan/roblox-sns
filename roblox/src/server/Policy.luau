--!strict
type Result = { ok: boolean, data: any?, code: string? }
type Access = { canShareContent: boolean, canLoadEndlessly: boolean }

local Policy = {}

function Policy.read(result: Result): Access
	local info = if result.ok then result.data else {}
	return {
		canShareContent = info.IsContentSharingAllowed == true,
		canLoadEndlessly = info.IsEndlessContentLoadAllowed == true,
	}
end

function Policy.guard(check: (Player) -> boolean, handler: (Player, ...any) -> any): (Player, ...any) -> any
	return function(player: Player, ...: any)
		if not check(player) then
			return { ok = false, code = "CONTENT_SHARING_NOT_ALLOWED" }
		end
		return handler(player, ...)
	end
end

return Policy
