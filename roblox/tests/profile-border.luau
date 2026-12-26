local fs = require("@lune/fs")
local luau = require("@lune/luau")

local function load(name, modules, globals)
	local environment = table.clone(globals)
	local parent = {}
	for moduleName in modules do
		parent[moduleName] = moduleName
	end
	environment.script = { Parent = parent }
	environment.require = function(moduleName)
		return modules[moduleName]
	end
	return luau.load(fs.readFile(`roblox/src/client/{name}.luau`), {
		debugName = name,
		environment = environment,
	})()
end

local function createSignal()
	return { Connect = function() end }
end

local function createButton()
	local button = { Visible = true, Interactable = true }
	local onActivated
	button.Activated = {
		Connect = function(_, callback)
			onActivated = callback
		end,
	}
	function button.press()
		if button.Visible and button.Interactable then
			onActivated()
		end
	end
	return button
end

local function findChild(parent, name)
	return parent[name]
end

local function createRemotes(responses, requests)
	return {
		WaitForChild = function(_, name)
			return {
				InvokeServer = function(_, value)
					table.insert(requests, { name = name, value = value })
					return responses[name]
				end,
			}
		end,
	}
end

local ERRORS = {
	messageFor = function(code)
		return code
	end,
}

local function openProfile(border)
	local screen = {
		FindFirstChild = findChild,
		GetPropertyChangedSignal = createSignal,
		Grid = {
			Template = { FindFirstChild = findChild },
			GetPropertyChangedSignal = createSignal,
			AbsoluteWindowSize = { X = 300, Y = 300 },
		},
		Avatar = { BorderStroke = { Enabled = border == nil } },
	}
	for _, name in { "HandleLabel", "BioLabel", "PostCount", "FollowerCount", "FollowingCount" } do
		screen[name] = {}
	end
	for _, name in { "EditButton", "FollowButton", "MoreButton", "CloseButton" } do
		screen[name] = createButton()
	end
	local nothing = function() end
	local Profile = load("Profile", {
		Errors = ERRORS,
		OutfitLoader = { new = nothing },
		OutfitView = {},
		ProfileEdit = { start = nothing },
		ProfileGrid = {
			COLUMNS = 3,
			visibleRange = function()
				return 1, 0
			end,
		},
		Screens = { show = nothing },
		UserList = { start = nothing },
	}, {
		Color3 = {
			fromRGB = function(red, green, blue)
				return `{red},{green},{blue}`
			end,
		},
		UDim2 = { fromOffset = nothing },
		Vector2 = { zero = { X = 0, Y = 0 } },
	})
	local app = {
		Profile = screen,
		FindFirstChild = findChild,
		GetDescendants = function()
			return {}
		end,
	}
	local profile = {
		userId = 3,
		handle = "minji",
		border = border,
		postCount = 0,
		followerCount = 0,
		followingCount = 0,
		posts = {},
	}
	Profile.start(app, createRemotes({
		GetMe = { ok = true, handle = "junho", canLoadEndlessly = true },
		GetProfile = { ok = true, profile = profile },
	}, {})).open("minji")
	assert(screen.HandleLabel.Text == "@minji")
	return screen.Avatar.BorderStroke
end

local function openEdit(decorations, saved)
	local state = { requests = {}, savedCount = 0 }
	local screen = {
		HandleInput = {},
		BioInput = {},
		ErrorLabel = {},
		PointsLabel = {},
		CloseButton = createButton(),
		SaveHandleButton = createButton(),
		SaveBioButton = createButton(),
		Borders = {
			FindFirstChild = findChild,
			NONE = createButton(),
			SILVER = createButton(),
			GOLD = createButton(),
		},
	}
	screen.Borders.SILVER.Lock = { Visible = false }
	screen.Borders.GOLD.Lock = { Visible = false }
	state.screen = screen
	local profile = {
		Visible = true,
		EditButton = createButton(),
		HandleLabel = { Text = "@minji" },
		BioLabel = { Text = "" },
	}
	local ProfileEdit = load("ProfileEdit", {
		Errors = ERRORS,
		Handle = {},
		Screens = {
			show = function(_, name)
				screen.Visible = name == "ProfileEdit"
				profile.Visible = name == "Profile"
			end,
		},
	}, {})
	ProfileEdit.start(
		{ FindFirstChild = findChild, Profile = profile, ProfileEdit = screen },
		createRemotes({ GetDecorations = decorations, SetBorder = saved }, state.requests),
		function()
			state.savedCount += 1
		end
	)
	profile.EditButton.press()
	assert(#state.requests == 1 and state.requests[1].name == "GetDecorations")
	return state
end

local function decorationsWith(points)
	return {
		ok = true,
		points = points,
		decorations = {
			{ type = "BACKGROUND", name = "SUNSET", requiredPoints = 50 },
			{ type = "BORDER", name = "SILVER", requiredPoints = 100 },
			{ type = "BACKGROUND", name = "NIGHT", requiredPoints = 200 },
			{ type = "BORDER", name = "GOLD", requiredPoints = 300 },
		},
	}
end

local FAILED = { ok = false, code = "SERVER_ERROR" }

local function assertLocked(button, locked)
	assert(button.Lock.Visible == locked and button.Interactable == not locked)
end

local tests = {}

tests["프로필 테두리가 GOLD면 금색으로 켜지고 없으면 꺼진다"] = function()
	local gold = openProfile("GOLD")
	assert(gold.Enabled and gold.Color == "212,175,55")
	assert(openProfile(nil).Enabled == false)
end

tests["150점이면 SILVER는 열리고 GOLD는 잠긴다"] = function()
	local screen = openEdit(decorationsWith(150)).screen
	assertLocked(screen.Borders.SILVER, false)
	assertLocked(screen.Borders.GOLD, true)
	assert(screen.PointsLabel.Text == "내 점수 150점")
end

tests["꾸미기 목록을 받지 못하면 NONE만 누를 수 있다"] = function()
	local screen = openEdit(FAILED).screen
	assertLocked(screen.Borders.SILVER, true)
	assertLocked(screen.Borders.GOLD, true)
	assert(screen.Borders.NONE.Interactable)
end

tests["테두리를 누르면 저장하고 프로필을 다시 부른다"] = function()
	for name, border in { SILVER = "SILVER", NONE = "" } do
		local state = openEdit(decorationsWith(150), { ok = true })
		state.screen.Borders[name].press()
		assert(#state.requests == 2 and state.requests[2].name == "SetBorder")
		assert(state.requests[2].value == border and state.savedCount == 1)
		assertLocked(state.screen.Borders.GOLD, true)
	end
end

tests["점수가 모자라 저장하지 못하면 오류를 보여주고 프로필을 다시 부르지 않는다"] = function()
	local state = openEdit(decorationsWith(150), { ok = false, code = "DECORATION_LOCKED" })
	state.screen.Borders.SILVER.press()
	assert(state.screen.ErrorLabel.Text == "DECORATION_LOCKED" and state.savedCount == 0)
	assertLocked(state.screen.Borders.SILVER, false)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
