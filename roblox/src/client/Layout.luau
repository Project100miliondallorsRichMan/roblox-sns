--!strict

local Screens = require("./Screens")

local DESKTOP_MIN_WIDTH = 900
local SIDEBAR_WIDTH = 220
local RIGHT_PANEL_WIDTH = 280
local FEED_MAX_WIDTH = 560
local TAB_BAR_HEIGHT = 60

local Layout = {}

function Layout.modeFor(viewportWidth: number): "Desktop" | "Mobile"
	return if viewportWidth >= DESKTOP_MIN_WIDTH then "Desktop" else "Mobile"
end

function Layout.feedWidth(viewportWidth: number): number
	if Layout.modeFor(viewportWidth) == "Mobile" then
		return viewportWidth
	end
	return math.min(FEED_MAX_WIDTH, viewportWidth - SIDEBAR_WIDTH - RIGHT_PANEL_WIDTH)
end

function Layout.apply(app: ScreenGui, viewportWidth: number): ()
	local content = app:FindFirstChild("Content") :: Frame
	local sidebar = content:FindFirstChild("Sidebar") :: Frame
	local feed = content:FindFirstChild("Feed") :: Frame
	local rightPanel = content:FindFirstChild("RightPanel") :: Frame
	local tabBar = content:FindFirstChild("TabBar") :: Frame

	local isDesktop = Layout.modeFor(viewportWidth) == "Desktop"
	local feedOffset = if isDesktop then (SIDEBAR_WIDTH - RIGHT_PANEL_WIDTH) / 2 else 0
	local reservedHeight = if isDesktop then 0 else TAB_BAR_HEIGHT

	sidebar.Visible = isDesktop
	rightPanel.Visible = isDesktop
	tabBar.Visible = not isDesktop
	feed.Position = UDim2.new(0.5, feedOffset, 0, 0)
	feed.Size = UDim2.new(0, Layout.feedWidth(viewportWidth), 1, -reservedHeight)

	for _, name in Screens.NAMES do
		local screen = app:FindFirstChild(name) :: GuiObject?
		if screen then
			screen.Position = feed.Position
			screen.Size = UDim2.new(0, Layout.feedWidth(viewportWidth), 1, 0)
		end
	end
end

return Layout
