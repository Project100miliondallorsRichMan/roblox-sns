local fs = require("@lune/fs")
local luau = require("@lune/luau")

local now = 0
local scheduled = {}

local function advance(seconds)
	now += seconds
	local waiting = scheduled
	scheduled = {}
	for _, item in waiting do
		if item.at <= now then
			item.callback()
		else
			table.insert(scheduled, item)
		end
	end
end

local Screens = luau.load(fs.readFile("roblox/src/client/Screens.luau"), {
	debugName = "Screens",
	environment = {
		task = {
			delay = function(seconds, callback)
				table.insert(scheduled, { at = now + seconds, callback = callback })
			end,
		},
	},
})()

local function createApp(visibleByName)
	local app = {}
	for name, visible in visibleByName do
		app[name] = { Visible = visible }
	end
	function app:FindFirstChild(name)
		return self[name]
	end
	return app
end

local function createScreen(initiallyVisible)
	local visible = initiallyVisible
	local callbacks = {}
	local methods = {}
	function methods:GetPropertyChangedSignal(property)
		assert(property == "Visible", property)
		return {
			Connect = function(_, callback)
				table.insert(callbacks, callback)
			end,
		}
	end
	return setmetatable({}, {
		__index = function(_, key)
			return if key == "Visible" then visible else methods[key]
		end,
		__newindex = function(_, key, value)
			assert(key == "Visible", key)
			if visible ~= value then
				visible = value
				for _, callback in callbacks do
					callback()
				end
			end
		end,
	})
end

local function createGuardedApp(visibleByName)
	local app = createApp({})
	for name, visible in visibleByName do
		app[name] = createScreen(visible)
	end
	app.Content = { Interactable = true }
	for _, name in { "Feed", "TabBar", "Sidebar", "RightPanel" } do
		app.Content[name] = { Interactable = true }
	end
	Screens.guard(app)
	return app
end

local function assertInteractable(app, expectedContent, expectedFeed, label)
	assert(app.Content.Interactable == expectedContent, `{label}: Content`)
	assert(app.Content.Feed.Interactable == expectedFeed, `{label}: Feed`)
	assert(app.Content.TabBar.Interactable == expectedFeed, `{label}: TabBar`)
	assert(app.Content.Sidebar.Interactable and app.Content.RightPanel.Interactable, `{label}: 옆 패널`)
end

local tests = {}

tests["하나를 열면 나머지가 닫힌다"] = function()
	local names = { "Compose", "Profile", "ProfileEdit", "UserList", "Comments", "Notifications" }
	for _, opened in names do
		local visibleByName = {}
		for _, name in names do
			visibleByName[name] = true
		end
		local app = createApp(visibleByName)
		app[opened].Visible = false
		Screens.show(app, opened)
		for _, name in names do
			assert(app[name].Visible == (name == opened), `{opened}을 열었을 때 {name}`)
		end
	end
end

tests["없는 화면은 건너뛰고 나머지를 바꾼다"] = function()
	local app = createApp({ Profile = false, UserList = true })
	Screens.show(app, "Profile")
	assert(app.Profile.Visible and not app.UserList.Visible)
	Screens.show(app, "Compose")
	assert(not app.Profile.Visible)
end

tests["Onboarding과 Content는 그대로 둔다"] = function()
	for _, visible in { true, false } do
		local app = createApp({ Onboarding = visible, Content = visible, Compose = false })
		Screens.show(app, "Compose")
		assert(app.Compose.Visible)
		assert(app.Onboarding.Visible == visible and app.Content.Visible == visible)
	end
end

tests["화면이 열리면 피드와 탭 바만 꺼지고 직접 닫으면 0.5초 뒤에 켜진다"] = function()
	local names = { "Compose", "Profile", "ProfileEdit", "UserList", "Comments", "Notifications" }
	local visibleByName = { Onboarding = false }
	for _, name in names do
		visibleByName[name] = false
	end
	local app = createGuardedApp(visibleByName)
	assertInteractable(app, true, true, "모두 닫힘")
	for _, name in names do
		app[name].Visible = true
		assertInteractable(app, true, false, `{name} 열림`)
		app[name].Visible = false
		assertInteractable(app, true, false, `{name} 닫힌 직후`)
		advance(0.375)
		assertInteractable(app, true, false, `{name} 닫히고 0.375초`)
		advance(0.125)
		assertInteractable(app, true, true, `{name} 닫히고 0.5초`)
	end
end

tests["다른 화면으로 바뀌어도 뒤가 꺼진 채다"] = function()
	local app = createGuardedApp({ Compose = false, Profile = false, Comments = false })
	for _, name in { "Comments", "Profile", "Compose" } do
		Screens.show(app, name)
		advance(1)
		assertInteractable(app, true, false, `{name}으로 바뀜`)
	end
	app.Compose.Visible = false
	advance(0.5)
	assertInteractable(app, true, true, "모두 닫힘")
end

tests["기다리는 동안 다른 화면을 열었다 닫으면 마지막에 닫힌 때부터 0.5초를 센다"] = function()
	local app = createGuardedApp({ Compose = true, Profile = false })
	app.Compose.Visible = false
	advance(0.25)
	app.Profile.Visible = true
	advance(0.125)
	app.Profile.Visible = false
	advance(0.125)
	assertInteractable(app, true, false, "Compose가 닫히고 0.5초")
	advance(0.375)
	assertInteractable(app, true, true, "Profile이 닫히고 0.5초")
end

tests["Onboarding이 보이면 처음부터 Content 전체가 꺼지고 닫으면 켜진다"] = function()
	local app = createGuardedApp({ Onboarding = true, Compose = false })
	assertInteractable(app, false, true, "시작")
	app.Onboarding.Visible = false
	assertInteractable(app, true, true, "닫힘")
	app.Onboarding.Visible = true
	assertInteractable(app, false, true, "다시 열림")
end

tests["Onboarding과 화면은 서로의 상태를 바꾸지 않는다"] = function()
	local app = createGuardedApp({ Onboarding = true, Compose = true })
	assertInteractable(app, false, false, "둘 다 열림")
	app.Compose.Visible = false
	advance(0.5)
	assertInteractable(app, false, true, "Onboarding이 남음")
	app.Compose.Visible = true
	app.Onboarding.Visible = false
	assertInteractable(app, true, false, "Compose가 남음")
end

tests["없는 화면은 건너뛰고 뒤를 막는다"] = function()
	local app = createGuardedApp({ UserList = false })
	assertInteractable(app, true, true, "닫힘")
	app.UserList.Visible = true
	assertInteractable(app, true, false, "열림")
	assertInteractable(createGuardedApp({}), true, true, "화면이 하나도 없음")
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
