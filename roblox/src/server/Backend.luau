--!strict
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local BackendTarget = require(script.Parent.BackendTarget)
local Budget = require(script.Parent.Budget)
local MockBackend = require(script.Parent.MockBackend)

local TIMEOUT_SECONDS = 5
local FORWARDED_CODES = {
	INVALID_HANDLE = true,
	HANDLE_TAKEN = true,
	HANDLE_CHANGE_LIMIT = true,
	TEXT_COOLDOWN = true,
	INVALID_TEXT = true,
	NOT_FOUND = true,
	ACCOUNT_SUSPENDED = true,
	DECORATION_LOCKED = true,
	ALREADY_REPORTED = true,
}

export type Result = { ok: boolean, data: any?, code: string? }

local Backend = {}
local budget = Budget.new({ wait = task.wait, now = os.clock })
local hasSecret = pcall(HttpService.GetSecret, HttpService, "server_secret")
local baseUrl = BackendTarget.choose(RunService:IsStudio(), hasSecret)

local function send(method: string, path: string, userId: number, body: { [string]: any }?): Result
	assert(baseUrl, "백엔드 주소가 설정되지 않았습니다")
	local response = HttpService:RequestAsync({
		Url = baseUrl .. path,
		Method = method,
		Headers = {
			["Content-Type"] = "application/json",
			["X-Server-Secret"] = HttpService:GetSecret("server_secret"),
			["X-Roblox-User-Id"] = tostring(userId),
		} :: any,
		Body = if body then HttpService:JSONEncode(body) else nil,
		Timeout = TIMEOUT_SECONDS,
	} :: any)
	local decoded, data = pcall(HttpService.JSONDecode, HttpService, response.Body)
	assert(decoded and type(data) == "table", `HTTP {response.StatusCode}: 응답 본문이 객체가 아닙니다`)
	if response.Success then
		return { ok = true, data = data }
	end
	assert(FORWARDED_CODES[data.code], `HTTP {response.StatusCode} {data.code}`)
	return { ok = false, code = data.code }
end

function Backend.request(
	method: string,
	path: string,
	userId: number,
	body: { [string]: any }?,
	canWait: boolean?
): Result
	if baseUrl == nil then
		return MockBackend.respond(method, path, userId, body)
	end
	if not budget:acquire(userId, canWait == true) then
		warn(`요청 한도 초과: {method} {path} 유저 {userId}, 서버 전체 최근 1분 {budget:count()}회`)
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, result = pcall(send, method, path, userId, body)
	if succeeded then
		return result
	end
	warn(`백엔드 호출 실패: {method} {path} {result}`)
	return { ok = false, code = "SERVER_ERROR" }
end

return Backend
