--!strict

local Players = game:GetService("Players")

local Outfit = require(script.Parent.Outfit)

local FIELD_OF_VIEW = 30
local MARGIN = 1.1

local OutfitView = {}

function OutfitView.create(outfit: any): Model?
	local succeeded, result = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(Outfit.toDescription(outfit), Enum.HumanoidRigType.R15)
	end)
	if succeeded then
		return result
	end
	warn(`코디를 만들지 못했습니다: {result}`)
	return nil
end

function OutfitView.place(viewport: ViewportFrame, model: Model): ()
	local root = model.PrimaryPart :: BasePart
	root.Anchored = true
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end
	model:PivotTo(CFrame.identity)
	model.Parent = viewport:FindFirstChild("WorldModel")

	local center, size = model:GetBoundingBox()
	local distance = math.max(size.X, size.Y) * MARGIN / 2 / math.tan(math.rad(FIELD_OF_VIEW / 2)) + size.Z / 2
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.CFrame = CFrame.lookAt(center.Position - Vector3.zAxis * distance, center.Position)
	camera.Parent = model
	viewport.CurrentCamera = camera
end

return OutfitView
