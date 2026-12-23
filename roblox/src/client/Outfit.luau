--!strict
local Outfit = {}

local function toVector3(values: { number }): Vector3
	return Vector3.new(values[1], values[2], values[3])
end

function Outfit.toDescription(outfit: { [string]: any }): HumanoidDescription
	local description = Instance.new("HumanoidDescription")
	local properties = description :: any
	for _, group in { outfit.scales, outfit.bodyParts, outfit.clothes } do
		for name, value in group do
			properties[name] = value
		end
	end
	for name, hex in outfit.colors do
		properties[name] = Color3.fromHex(hex)
	end
	for _, accessory in outfit.accessories do
		local child = Instance.new("AccessoryDescription") :: any
		child.AssetId = accessory.assetId
		child.AccessoryType = (Enum.AccessoryType :: any)[accessory.type]
		child.IsLayered = accessory.isLayered
		if accessory.order ~= nil then
			child.Order = accessory.order
		end
		child.Position = toVector3(accessory.position)
		child.Rotation = toVector3(accessory.rotation)
		child.Scale = toVector3(accessory.scale)
		child.Parent = description
	end
	for _, makeup in outfit.makeup do
		local child = Instance.new("MakeupDescription") :: any
		child.AssetId = makeup.assetId
		child.MakeupType = (Enum.MakeupType :: any)[makeup.type]
		child.Order = makeup.order
		child.Parent = description
	end
	return description
end

return Outfit
