--!strict

local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local BLANK_COLOR = Color3.fromRGB(200, 200, 200)
local PULSE_TRANSPARENCY = 0.4
local PULSE_INFO = TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

local Skeleton = {}

local function withDescendants(card: GuiObject): { any }
	local instances: { any } = card:GetDescendants()
	table.insert(instances, card)
	return instances
end

local function hasBackground(instance: any): boolean
	return instance:IsA("GuiObject") and instance.BackgroundTransparency < 1
end

function Skeleton.count(windowHeight: number, cardHeight: number): number
	return if cardHeight <= 0 then 0 else math.max(1, math.ceil(windowHeight / cardHeight))
end

function Skeleton.blank(card: GuiObject)
	for _, instance in withDescendants(card) do
		if instance:IsA("TextLabel") or instance:IsA("TextButton") or instance:IsA("TextBox") then
			instance.Text = ""
		elseif instance:IsA("ImageLabel") or instance:IsA("ImageButton") then
			instance.Image = ""
		elseif instance:IsA("ViewportFrame") then
			instance.Visible = false
		end
		if hasBackground(instance) then
			instance.BackgroundColor3 = BLANK_COLOR
		end
	end
end

function Skeleton.pulse(card: GuiObject)
	if GuiService.ReducedMotionEnabled then
		return
	end
	for _, instance in withDescendants(card) do
		if hasBackground(instance) then
			instance.BackgroundTransparency = 0
			local tween = TweenService:Create(instance, PULSE_INFO, { BackgroundTransparency = PULSE_TRANSPARENCY })
			card.Destroying:Connect(function()
				tween:Cancel()
			end)
			tween:Play()
		end
	end
end

return Skeleton
