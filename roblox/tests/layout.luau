local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local Screens = require("../src/client/Screens")

local Layout = luau.load(fs.readFile("roblox/src/client/Layout.luau"), {
	debugName = "Layout",
	environment = {
		UDim2 = roblox.UDim2,
		require = function(path)
			assert(path == "./Screens", path)
			return Screens
		end,
	},
})()

local SCREEN_NAMES = { "Compose", "Profile", "ProfileEdit", "UserList", "Comments", "Notifications" }

local function createFrame(name, parent)
	local frame = roblox.Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = roblox.Vector2.new(0.5, 0)
	frame.Position = roblox.UDim2.fromOffset(7, 7)
	frame.Size = roblox.UDim2.fromOffset(7, 7)
	frame.Parent = parent
	return frame
end

local function createApp(screenNames)
	local app = roblox.Instance.new("ScreenGui")
	local content = createFrame("Content", app)
	for _, name in { "Sidebar", "Feed", "RightPanel", "TabBar" } do
		createFrame(name, content)
	end
	for _, name in screenNames do
		createFrame(name, app)
	end
	return app
end

local function horizontal(frame, viewportWidth)
	local width = viewportWidth * frame.Size.X.Scale + frame.Size.X.Offset
	local anchor = viewportWidth * frame.Position.X.Scale + frame.Position.X.Offset
	return anchor - width * frame.AnchorPoint.X, width
end

local function assertScreens(viewportWidth, expectedLeft, expectedWidth)
	local app = createApp(SCREEN_NAMES)
	Layout.apply(app, viewportWidth)
	local feedLeft, feedWidth = horizontal(app.Content.Feed, viewportWidth)
	assert(feedLeft == expectedLeft and feedWidth == expectedWidth, `{viewportWidth} Feed: {feedLeft}, {feedWidth}`)
	for _, name in SCREEN_NAMES do
		local screen = app:FindFirstChild(name)
		local left, width = horizontal(screen, viewportWidth)
		assert(left == expectedLeft and width == expectedWidth, `{viewportWidth} {name}: {left}, {width}`)
		assert(screen.Position.Y == roblox.UDim.new(0, 0), `{viewportWidth} {name} 세로 위치`)
		assert(screen.Size.Y == roblox.UDim.new(1, 0), `{viewportWidth} {name} 높이`)
	end
end

local tests = {}

tests["폭 1280과 1085에서 모든 화면이 피드와 같은 자리에 있다"] = function()
	assertScreens(1280, 330, 560)
	assertScreens(1085, 232.5, 560)
end

tests["피드가 560보다 좁아져도 모든 화면이 피드와 같다"] = function()
	assertScreens(900, 220, 400)
end

tests["폭 390에서 모든 화면이 전체 폭이고 가운데에 있다"] = function()
	assertScreens(390, 0, 390)
end

tests["화면이 하나도 없어도 피드를 배치한다"] = function()
	local app = createApp({})
	Layout.apply(app, 1280)
	local left, width = horizontal(app.Content.Feed, 1280)
	assert(left == 330 and width == 560, `{left}, {width}`)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
