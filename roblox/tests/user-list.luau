local fs = require("@lune/fs")
local luau = require("@lune/luau")

local SOURCE = fs.readFile("roblox/src/client/UserList.luau")

local function createButton(text)
	local button = { Text = text, Visible = true, Interactable = true }
	local onActivated
	button.Activated = {
		Connect = function(_, callback)
			onActivated = callback
		end,
	}
	function button.press()
		if button.Visible and button.Interactable and onActivated then
			onActivated()
		end
	end
	return button
end

local function setup(responses, unblock)
	local state = { time = 100, items = {}, requests = {}, unblocked = {}, profiles = {} }
	local template = {}
	function template.Clone()
		local item = createButton()
		item.Avatar = {}
		item.HandleLabel = {}
		item.UnblockButton = createButton("해제")
		item.UnblockButton.Visible = false
		function item.Destroy()
			table.remove(state.items, table.find(state.items, item))
		end
		table.insert(state.items, item)
		return item
	end
	local searchInput = {}
	function searchInput.GetPropertyChangedSignal()
		return { Connect = function() end }
	end
	local screen = {
		List = { Template = template },
		TitleLabel = {},
		SearchInput = searchInput,
		MoreButton = createButton(),
		CloseButton = createButton(),
	}
	state.screen = screen

	local modules = {
		Errors = {
			messageFor = function(code)
				return code
			end,
		},
		Screens = {
			show = function(_, name)
				state.shown = name
				screen.Visible = name == "UserList"
			end,
		},
	}
	local UserList = luau.load(SOURCE, {
		debugName = "UserList",
		environment = {
			script = { Parent = { Errors = "Errors", Screens = "Screens" } },
			require = function(name)
				return modules[name]
			end,
			Vector2 = { zero = 0 },
			os = {
				clock = function()
					return state.time
				end,
			},
			task = {
				wait = function(seconds)
					state.time += math.max(0, seconds)
				end,
			},
		},
	})()
	state.userList = UserList.start({
		FindFirstChild = function()
			return screen
		end,
		GetDescendants = function()
			return {}
		end,
	}, {
		WaitForChild = function(_, name)
			return {
				InvokeServer = function(_, ...)
					table.insert(state.requests, { name = name, arguments = table.pack(...) })
					return responses[#state.requests]
				end,
			}
		end,
	}, function(handle)
		table.insert(state.profiles, handle)
	end, function(userId)
		table.insert(state.unblocked, userId)
		return unblock(state)
	end)
	return state
end

local MINJI = { userId = 3, handle = "minji" }
local JUNHO = { userId = 4, handle = "junho" }

local function succeed()
	return { ok = true }
end

local tests = {}

tests["차단 목록은 커서 없이 열고 더 보기는 받은 커서로 부른다"] = function()
	local state = setup({
		{ ok = true, users = { MINJI }, nextCursor = 9 },
		{ ok = true, users = { JUNHO } },
	}, succeed)
	state.userList.openBlocks()
	assert(state.shown == "UserList" and state.screen.TitleLabel.Text == "차단 목록")
	assert(state.requests[1].name == "GetBlocks" and state.requests[1].arguments[1] == nil)
	assert(state.screen.MoreButton.Text == "더 보기")
	state.screen.MoreButton.press()
	assert(#state.requests == 2 and state.requests[2].name == "GetBlocks")
	assert(state.requests[2].arguments[1] == 9)
	assert(#state.items == 2 and not state.screen.MoreButton.Visible)
	state.screen.CloseButton.press()
	assert(state.shown == "Profile" and #state.items == 0)
end

tests["차단 목록 항목은 해제 버튼만 있고 팔로워 항목은 프로필로 간다"] = function()
	local state = setup({
		{ ok = true, users = { MINJI } },
		{ ok = true, users = { MINJI } },
	}, succeed)
	state.userList.openBlocks()
	assert(state.items[1].UnblockButton.Visible)
	state.items[1].press()
	assert(#state.profiles == 0 and state.screen.Visible)
	state.userList.openFollowers(7)
	assert(state.requests[2].name == "GetFollowers" and state.requests[2].arguments[1] == 7)
	assert(#state.items == 1 and not state.items[1].UnblockButton.Visible)
	state.items[1].press()
	assert(#state.profiles == 1 and state.profiles[1] == "minji")
end

tests["해제하면 항목이 사라지고 마지막이면 안내가 보인다"] = function()
	local state = setup({ { ok = true, users = { MINJI, JUNHO } } }, function(state)
		local button = state.items[1].UnblockButton
		assert(button.Text == "해제 중..." and not button.Interactable)
		return { ok = true }
	end)
	state.userList.openBlocks()
	state.items[1].UnblockButton.press()
	assert(state.unblocked[1] == 3 and #state.items == 1)
	assert(state.items[1].HandleLabel.Text == "@junho" and not state.screen.MoreButton.Visible)
	state.items[1].UnblockButton.press()
	assert(state.unblocked[2] == 4 and #state.items == 0)
	assert(state.screen.MoreButton.Visible and state.screen.MoreButton.Text == "차단한 유저가 없어요")
end

tests["해제하지 못하면 항목이 남고 다시 시도할 수 있다"] = function()
	local state = setup({ { ok = true, users = { MINJI } } }, function(state)
		return { ok = #state.unblocked == 2, code = "SERVER_ERROR" }
	end)
	state.userList.openBlocks()
	local button = state.items[1].UnblockButton
	button.press()
	assert(#state.items == 1 and button.Text == "다시 시도" and button.Interactable)
	assert(not state.screen.MoreButton.Visible)
	button.press()
	assert(#state.unblocked == 2 and #state.items == 0)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
