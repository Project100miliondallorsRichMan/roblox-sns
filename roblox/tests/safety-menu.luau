local fs = require("@lune/fs")
local luau = require("@lune/luau")

local SOURCE = fs.readFile("roblox/src/client/SafetyMenu.luau")

local function createButton(name, isShown)
	local button = { Name = name, Visible = true, Interactable = true }
	local onActivated
	button.Activated = {
		Connect = function(_, callback)
			onActivated = callback
		end,
	}
	function button.IsA(_, className)
		return className == "GuiButton"
	end
	function button.press()
		if button.Visible and button.Interactable and isShown() then
			onActivated()
		end
	end
	return button
end

local function setup()
	local state = { time = 100, reports = {}, blocks = {}, changes = {} }
	local menu
	local reasons = { Visible = false }
	local function isMenuShown()
		return menu.Visible
	end
	local function isReasonShown()
		return menu.Visible and reasons.Visible
	end
	state.spam = createButton("SPAM", isReasonShown)
	state.abuse = createButton("ABUSE", isReasonShown)
	function reasons.GetChildren()
		return { state.spam, state.abuse }
	end
	menu = createButton("SafetyMenu", function()
		return true
	end)
	menu.Panel = {
		TitleLabel = {},
		NoticeLabel = {},
		CloseButton = createButton("CloseButton", isMenuShown),
		BlockButton = createButton("BlockButton", isMenuShown),
		ReportButton = createButton("ReportButton", isMenuShown),
		Reasons = reasons,
	}
	state.panel = menu.Panel

	local remotes = {
		Report = {
			InvokeServer = function(_, payload)
				table.insert(state.reports, payload)
				return { ok = true }
			end,
		},
		BlockUser = {
			InvokeServer = function(_, userId, blocked)
				table.insert(state.blocks, { userId = userId, blocked = blocked })
				return state.blockResponse or { ok = true }
			end,
		},
	}
	local SafetyMenu = luau.load(SOURCE, {
		debugName = "SafetyMenu",
		environment = {
			script = { Parent = {} },
			require = function()
				return {}
			end,
			os = {
				clock = function()
					return state.time
				end,
			},
		},
	})()
	local safetyMenu = SafetyMenu.start({
		FindFirstChild = function()
			return menu
		end,
	}, {
		WaitForChild = function(_, name)
			return assert(remotes[name])
		end,
	}, function(userId, blocked)
		table.insert(state.changes, { userId = userId, blocked = blocked })
	end)
	state.unblock = safetyMenu.unblock

	function state.open()
		safetyMenu.open({ type = "POST", id = 7, userId = 3, handle = "minji" })
	end

	return state
end

local tests = {}

tests["신고하기 직후 사유를 누르면 신고하지 않는다"] = function()
	local state = setup()
	state.open()
	state.panel.ReportButton.press()
	assert(state.panel.Reasons.Visible)
	state.spam.press()
	assert(#state.reports == 0 and state.panel.Reasons.Visible)
end

tests["신고하기 뒤 0.33초 간격으로 열 번 눌러도 신고하지 않는다"] = function()
	local state = setup()
	state.open()
	state.panel.ReportButton.press()
	for _ = 1, 10 do
		state.time += 0.33
		state.spam.press()
		assert(#state.reports == 0)
	end
end

tests["1초 쉬고 누르면 그 사유로 한 번만 신고한다"] = function()
	local state = setup()
	state.open()
	state.panel.ReportButton.press()
	state.time += 1
	state.abuse.press()
	state.abuse.press()
	assert(#state.reports == 1)
	local report = state.reports[1]
	assert(report.targetType == "POST" and report.targetId == 7 and report.reason == "ABUSE")
	assert(state.panel.NoticeLabel.Text == "신고했어요.")
end

tests["메뉴를 닫았다가 다시 열어도 신고하기 직후에는 신고하지 않는다"] = function()
	local state = setup()
	state.open()
	state.panel.ReportButton.press()
	state.time += 2
	state.panel.CloseButton.press()
	state.open()
	state.panel.ReportButton.press()
	state.spam.press()
	assert(#state.reports == 0)
	state.time += 1
	state.spam.press()
	assert(#state.reports == 1)
end

tests["차단 목록에서 해제하면 숨김을 풀고 메뉴에 차단하기가 보인다"] = function()
	local state = setup()
	state.open()
	state.panel.BlockButton.press()
	state.panel.BlockButton.press()
	assert(state.panel.BlockButton.Text == "차단 해제")
	assert(state.unblock(3).ok)
	assert(#state.blocks == 2 and state.blocks[2].userId == 3 and state.blocks[2].blocked == false)
	assert(#state.changes == 2 and state.changes[2].userId == 3 and state.changes[2].blocked == false)
	state.open()
	assert(state.panel.BlockButton.Text == "차단하기")
end

tests["차단 목록에서 해제하지 못하면 응답을 돌려주고 차단을 유지한다"] = function()
	local state = setup()
	state.open()
	state.panel.BlockButton.press()
	state.panel.BlockButton.press()
	state.blockResponse = { ok = false, code = "SERVER_ERROR" }
	assert(state.unblock(3) == state.blockResponse)
	assert(#state.changes == 1)
	state.open()
	assert(state.panel.BlockButton.Text == "차단 해제")
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
