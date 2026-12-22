--!strict
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local BASE_URL = ""
local TIMEOUT_SECONDS = 5

export type Result = { ok: boolean, data: any?, code: string? }

local Backend = {}

local function send(method: string, path: string, userId: number, body: { [string]: any }): any
	assert(BASE_URL ~= "", "백엔드 주소가 설정되지 않았습니다")
	local response = HttpService:RequestAsync({
		Url = BASE_URL .. path,
		Method = method,
		Headers = {
			["Content-Type"] = "application/json",
			["X-Server-Secret"] = HttpService:GetSecret("server_secret"),
			["X-Roblox-User-Id"] = tostring(userId),
		} :: any,
		Body = HttpService:JSONEncode(body),
		Timeout = TIMEOUT_SECONDS,
	} :: any)
	assert(response.Success, `HTTP {response.StatusCode}`)
	local data = HttpService:JSONDecode(response.Body)
	assert(type(data) == "table", "응답 본문이 객체가 아닙니다")
	return data
end

function Backend.request(method: string, path: string, userId: number, body: { [string]: any }): Result
	if BASE_URL == "" and RunService:IsStudio() then
		return { ok = true, data = { hiddenUserIds = {} } }
	end
	local succeeded, result = pcall(send, method, path, userId, body)
	if succeeded then
		return { ok = true, data = result }
	end
	warn(`백엔드 호출 실패: {method} {path} {result}`)
	return { ok = false, code = "SERVER_ERROR" }
end

return Backend
