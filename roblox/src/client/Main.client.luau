--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Comments = require(script.Parent.Comments)
local Compose = require(script.Parent.Compose)
local Feed = require(script.Parent.Feed)
local Layout = require(script.Parent.Layout)
local Onboarding = require(script.Parent.Onboarding)
local Profile = require(script.Parent.Profile)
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

local profile = Profile.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder)
local comments = Comments.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder, profile and profile.open)
local feed = Feed.start(
	app,
	ReplicatedStorage:WaitForChild("Remotes") :: Folder,
	profile and profile.open,
	comments and comments.open
)
local compose = Compose.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder, feed and feed.add)
Topic.start(
	app,
	ReplicatedStorage:WaitForChild("Remotes") :: Folder,
	compose and compose.open,
	feed and feed.showTopic
)
Summary.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder)
Onboarding.start(app, ReplicatedStorage:WaitForChild("Remotes") :: Folder)
