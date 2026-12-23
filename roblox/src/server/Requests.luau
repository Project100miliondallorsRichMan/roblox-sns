--!strict
local MAX_ID = 2 ^ 53

type Result = { ok: boolean, data: any?, code: string? }

local Requests = {}

function Requests.isId(value: any): boolean
	return type(value) == "number" and value >= 1 and value <= MAX_ID and value % 1 == 0
end

function Requests.runExclusive(pending: { [number]: any }, userId: number, work: () -> Result): Result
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
		warn(`요청 처리 실패: {result}`)
		return { ok = false, code = "SERVER_ERROR" }
	end
	return result
end

return Requests
