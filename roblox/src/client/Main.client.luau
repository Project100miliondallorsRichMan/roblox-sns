--!strict

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Layout = require(script.Parent.Layout)

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)

local app = StarterGui:WaitForChild("App"):Clone() :: ScreenGui
app.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local camera = Workspace.CurrentCamera

local function updateLayout()
	Layout.apply(app, camera.ViewportSize.X)
end

camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateLayout)
updateLayout()
