local Screens = require("../src/client/Screens")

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

local tests = {}

tests["하나를 열면 나머지가 닫힌다"] = function()
	local names = { "Compose", "Profile", "ProfileEdit", "UserList", "Comments" }
	for _, opened in names do
		local app = createApp({ Compose = true, Profile = true, ProfileEdit = true, UserList = true, Comments = true })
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

for name, test in tests do
	test()
	print("통과: " .. name)
end
