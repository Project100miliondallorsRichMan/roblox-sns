--!strict
local Outfit = {}

local function toHex(color: Color3): string
	return color:ToHex():upper()
end

local function toArray(vector: Vector3): { number }
	return { vector.X, vector.Y, vector.Z }
end

function Outfit.fromDescription(description: HumanoidDescription): { [string]: any }
	local accessories = {}
	local makeup = {}
	for _, child in description:GetChildren() :: { any } do
		if child.ClassName == "AccessoryDescription" then
			table.insert(accessories, {
				assetId = child.AssetId,
				type = child.AccessoryType.Name,
				isLayered = child.IsLayered,
				order = if child.IsLayered then child.Order else nil,
				position = toArray(child.Position),
				rotation = toArray(child.Rotation),
				scale = toArray(child.Scale),
			})
		elseif child.ClassName == "MakeupDescription" then
			table.insert(makeup, {
				assetId = child.AssetId,
				type = child.MakeupType.Name,
				order = child.Order,
			})
		end
	end
	return {
		scales = {
			HeightScale = description.HeightScale,
			WidthScale = description.WidthScale,
			DepthScale = description.DepthScale,
			HeadScale = description.HeadScale,
			BodyTypeScale = description.BodyTypeScale,
			ProportionScale = description.ProportionScale,
		},
		bodyParts = {
			Head = description.Head,
			Face = description.Face,
			Torso = description.Torso,
			LeftArm = description.LeftArm,
			RightArm = description.RightArm,
			LeftLeg = description.LeftLeg,
			RightLeg = description.RightLeg,
		},
		colors = {
			HeadColor = toHex(description.HeadColor),
			TorsoColor = toHex(description.TorsoColor),
			LeftArmColor = toHex(description.LeftArmColor),
			RightArmColor = toHex(description.RightArmColor),
			LeftLegColor = toHex(description.LeftLegColor),
			RightLegColor = toHex(description.RightLegColor),
		},
		clothes = {
			Shirt = description.Shirt,
			Pants = description.Pants,
			GraphicTShirt = description.GraphicTShirt,
		},
		accessories = accessories,
		makeup = makeup,
	}
end

return Outfit
