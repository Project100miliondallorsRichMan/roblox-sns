local Outfit = require("../src/server/Outfit")

local function fakeColor(hex)
	return {
		ToHex = function()
			return hex
		end,
	}
end

local function fakeDescription(accessories)
	return {
		HeightScale = 1.05,
		WidthScale = 0.9,
		DepthScale = 0.95,
		HeadScale = 1,
		BodyTypeScale = 0.3,
		ProportionScale = 0,
		Head = 11,
		Face = 12,
		Torso = 13,
		LeftArm = 14,
		RightArm = 15,
		LeftLeg = 16,
		RightLeg = 17,
		HeadColor = fakeColor("f5cd30"),
		TorsoColor = fakeColor("ec008c"),
		LeftArmColor = fakeColor("0000ff"),
		RightArmColor = fakeColor("00ff00"),
		LeftLegColor = fakeColor("ff0000"),
		RightLegColor = fakeColor("abcdef"),
		Shirt = 21,
		Pants = 22,
		GraphicTShirt = 23,
		GetAccessories = function(_, includeRigidAccessories)
			assert(includeRigidAccessories == true)
			return accessories
		end,
	}
end

local function expectFields(actual, expected)
	for key, value in expected do
		assert(actual[key] == value, `{key}: {actual[key]}`)
	end
	for key in actual do
		assert(expected[key] ~= nil, `형식에 없는 필드: {key}`)
	end
end

local tests = {}

tests["체형과 신체 부위 값이 그대로 옮겨진다"] = function()
	local outfit = Outfit.fromDescription(fakeDescription({}))
	expectFields(outfit.scales, {
		HeightScale = 1.05,
		WidthScale = 0.9,
		DepthScale = 0.95,
		HeadScale = 1,
		BodyTypeScale = 0.3,
		ProportionScale = 0,
	})
	expectFields(outfit.bodyParts, {
		Head = 11,
		Face = 12,
		Torso = 13,
		LeftArm = 14,
		RightArm = 15,
		LeftLeg = 16,
		RightLeg = 17,
	})
	expectFields(outfit.clothes, { Shirt = 21, Pants = 22, GraphicTShirt = 23 })
end

tests["색 6개가 대문자 HEX다"] = function()
	expectFields(Outfit.fromDescription(fakeDescription({})).colors, {
		HeadColor = "F5CD30",
		TorsoColor = "EC008C",
		LeftArmColor = "0000FF",
		RightArmColor = "00FF00",
		LeftLegColor = "FF0000",
		RightLegColor = "ABCDEF",
	})
end

tests["일반과 레이어드 액세서리가 구분되고 order, puffiness가 유지된다"] = function()
	local accessories = Outfit.fromDescription(fakeDescription({
		{ AssetId = 31, AccessoryType = { Name = "Hat" }, IsLayered = false },
		{ AssetId = 32, AccessoryType = { Name = "Jacket" }, IsLayered = true, Order = 2, Puffiness = 0.5 },
	})).accessories
	assert(#accessories == 2)
	expectFields(accessories[1], { assetId = 31, type = "Hat", isLayered = false })
	expectFields(accessories[2], { assetId = 32, type = "Jacket", isLayered = true, order = 2, puffiness = 0.5 })
end

tests["액세서리가 없으면 빈 배열이다"] = function()
	local accessories = Outfit.fromDescription(fakeDescription({})).accessories
	assert(type(accessories) == "table" and next(accessories) == nil)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
