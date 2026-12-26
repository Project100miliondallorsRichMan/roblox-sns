--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Comments = require(script.Parent.Comments)
local Compose = require(script.Parent.Compose)
local Feed = require(script.Parent.Feed)
local Layout = require(script.Parent.Layout)
local Notifications = require(script.Parent.Notifications)
local Onboarding = require(script.Parent.Onboarding)
local Profile = require(script.Parent.Profile)
local SafetyMenu = require(script.Parent.SafetyMenu)
local Screens = require(script.Parent.Screens)
local Summary = require(script.Parent.Summary)
local Topic = require(script.Parent.Topic)

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)

local app = StarterGui:WaitForChild("App"):Clone() :: ScreenGui
app.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local camera = Workspace.CurrentCamera

local function updateLayout()
	Layout.apply(app, camera.ViewportSize.X)
end

camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateLayout)
updateLayout()
Screens.guard(app)

local summary = Summary.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder)
local comments: any
local feed: any
local safetyMenu = SafetyMenu.start(
	app,
	ReplicatedStorage:WaitForChild("Remotes") :: Folder,
	function(userId: number, blocked: boolean)
		if feed then
			feed.setHidden(userId, blocked)
		end
		if comments then
			comments.setHidden(userId, blocked)
		end
	end
)
local openMenu = safetyMenu and safetyMenu.open
local profile = Profile.start(
	app,
	ReplicatedStorage:WaitForChild("Remotes") :: Folder,
	openMenu,
	summary,
	safetyMenu and safetyMenu.unblock
)
Notifications.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder, profile and profile.open)
comments = Comments.start(
	app,
	ReplicatedStorage:WaitForChild("Remotes") :: Folder,
	profile and profile.open,
	openMenu
)
feed = Feed.start(
	app,
	ReplicatedStorage:WaitForChild("Remotes") :: Folder,
	profile and profile.open,
	comments and comments.open,
	openMenu,
	function()
		if summary then
			summary.add("postCount", -1)
		end
	end
)
local compose = Compose.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder, function(post: any)
	if feed then
		feed.add(post)
	end
	if summary then
		summary.add("postCount", 1)
	end
end)
local retryTopic = Topic.start(
	app,
	ReplicatedStorage:WaitForChild("Remotes") :: Folder,
	compose and compose.open,
	feed and feed.showTopic
)
Onboarding.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder, function()
	if feed then
		task.spawn(feed.retry)
	end
	if retryTopic then
		task.spawn(retryTopic)
	end
end)
