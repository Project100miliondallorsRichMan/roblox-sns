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
	local state = { time = 100, reports = {} }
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

	local remote = {
		InvokeServer = function(_, payload)
			table.insert(state.reports, payload)
			return { ok = true }
		end,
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
			assert(name == "Report")
			return remote
		end,
	}, function() end)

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

for name, test in tests do
	test()
	print("통과: " .. name)
end
