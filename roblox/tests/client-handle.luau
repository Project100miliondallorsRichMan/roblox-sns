local fs = require("@lune/fs")
local luau = require("@lune/luau")

local Errors = require("../src/client/Errors")
local Handle = require("../src/client/Handle")

local Onboarding = luau.load(fs.readFile("roblox/src/client/Onboarding.luau"), {
	debugName = "Onboarding",
	environment = {
		script = { Parent = { Handle = "Handle" } },
		task = { wait = function() end },
		require = function(path)
			assert(path == "Handle", path)
			return Handle
		end,
	},
})()

local function createNode(children)
	function children:FindFirstChild(name)
		return self[name]
	end
	return children
end

local function startOnboarding(responses)
	local state = { calls = 0, retries = 0, loaded = 0 }
	local retryButton = { Activated = {} }
	function retryButton.Activated:Wait()
		state.retries += 1
	end
	local saveButton = { Activated = { Connect = function() end } }
	state.form = createNode({ HandleInput = {}, ErrorLabel = {}, SaveButton = saveButton })
	state.onboarding = createNode({
		Visible = true,
		Loading = {},
		Failed = createNode({ RetryButton = retryButton }),
		Form = state.form,
	})
	local getMe = {}
	function getMe:InvokeServer()
		state.calls += 1
		return responses[state.calls]
	end
	local remotes = {}
	function remotes:WaitForChild(name)
		return if name == "GetMe" then getMe else {}
	end
	Onboarding.start(createNode({ Onboarding = state.onboarding }), remotes, function()
		assert(state.calls == #responses, "성공하기 전에 알림")
		state.loaded += 1
	end)
	return state
end

local tests = {}

tests["핸들이 없고 공유할 수 있으면 설정이 필요하다"] = function()
	assert(Handle.needsSetup(nil, true) == true)
end

tests["핸들이 없고 공유가 제한되면 설정을 건너뛴다"] = function()
	assert(Handle.needsSetup(nil, false) == false)
end

tests["핸들이 있으면 공유 여부와 관계없이 설정을 건너뛴다"] = function()
	assert(Handle.needsSetup("minsu_01", true) == false)
	assert(Handle.needsSetup("minsu_01", false) == false)
end

tests["접속 정보를 다시 시도해 성공하면 한 번 알린다"] = function()
	local failure = { ok = false, code = "SERVER_ERROR" }
	local state = startOnboarding({ failure, failure, { ok = true, handle = "minsu_01", canShareContent = true } })
	assert(state.retries == 2 and state.loaded == 1)
	assert(not state.onboarding.Visible)
end

tests["핸들을 정해야 하는 유저도 접속 정보를 읽으면 바로 알린다"] = function()
	local state = startOnboarding({ { ok = false, code = "SERVER_ERROR" }, { ok = true, canShareContent = true } })
	assert(state.loaded == 1)
	assert(state.onboarding.Visible and state.form.Visible)
end

tests["공유 제한과 정지는 다른 화면과 같은 문구로 알린다"] = function()
	for _, code in { "CONTENT_SHARING_NOT_ALLOWED", "ACCOUNT_SUSPENDED" } do
		assert(Handle.messageFor(code) == Errors.messageFor(code), code)
		assert(Handle.messageFor(code) ~= Handle.messageFor("SERVER_ERROR"), code)
	end
end

tests["모르는 오류는 아이디 저장 실패 문구로 알린다"] = function()
	assert(Handle.messageFor("UNKNOWN") == "저장하지 못했어요. 잠시 뒤에 다시 시도해 주세요.")
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
