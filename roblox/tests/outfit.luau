local Outfit = require("../src/server/Outfit")

local function fakeColor(hex)
	return {
		ToHex = function()
			return hex
		end,
	}
end

local function fakeVector(x, y, z)
	return { X = x, Y = y, Z = z }
end

local function fakeAccessory(assetId, typeName, order)
	return {
		AssetId = assetId,
		AccessoryType = { Name = typeName },
		IsLayered = order ~= nil,
		Order = order,
		Position = fakeVector(0, 0, 0),
		Rotation = fakeVector(0, 0, 0),
		Scale = fakeVector(1, 1, 1),
	}
end

local function fakeDescription(accessories, children)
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
		GetChildren = function()
			return children or {}
		end,
	}
end

local function expectFields(actual, expected)
	for key, value in expected do
		if type(value) == "table" then
			expectFields(actual[key], value)
		else
			assert(actual[key] == value, `{key}: {actual[key]}`)
		end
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

tests["일반과 레이어드 액세서리가 구분되고 order가 유지된다"] = function()
	local accessories = Outfit.fromDescription(fakeDescription({
		fakeAccessory(31, "Hat"),
		fakeAccessory(32, "Jacket", 2),
	})).accessories
	expectFields(accessories, {
		{
			assetId = 31,
			type = "Hat",
			isLayered = false,
			position = { 0, 0, 0 },
			rotation = { 0, 0, 0 },
			scale = { 1, 1, 1 },
		},
		{
			assetId = 32,
			type = "Jacket",
			isLayered = true,
			order = 2,
			position = { 0, 0, 0 },
			rotation = { 0, 0, 0 },
			scale = { 1, 1, 1 },
		},
	})
end

tests["액세서리의 위치, 회전, 크기가 [x, y, z] 배열로 유지된다"] = function()
	local hat = fakeAccessory(31, "Hat")
	hat.Position = fakeVector(0.1, 0.2, 0.3)
	hat.Rotation = fakeVector(10, 20, 30)
	hat.Scale = fakeVector(1.1, 1.2, 1.3)
	local accessory = Outfit.fromDescription(fakeDescription({ hat })).accessories[1]
	expectFields(accessory.position, { 0.1, 0.2, 0.3 })
	expectFields(accessory.rotation, { 10, 20, 30 })
	expectFields(accessory.scale, { 1.1, 1.2, 1.3 })
end

tests["메이크업만 골라 번호, 종류, 순서를 유지한다"] = function()
	local makeup = Outfit.fromDescription(fakeDescription({}, {
		{ ClassName = "AccessoryDescription" },
		{ ClassName = "MakeupDescription", AssetId = 41, MakeupType = { Name = "Lip" }, Order = 1 },
	})).makeup
	expectFields(makeup, { { assetId = 41, type = "Lip", order = 1 } })
end

tests["메이크업이 없으면 빈 배열이다"] = function()
	local makeup = Outfit.fromDescription(fakeDescription({})).makeup
	assert(type(makeup) == "table" and next(makeup) == nil)
end

tests["저장한 뒤 옷을 갈아입어도 저장 당시 코디가 남는다"] = function()
	local hat = fakeAccessory(31, "Hat")
	local description = fakeDescription({ hat })
	local outfit = Outfit.fromDescription(description)
	description.Shirt = 99
	hat.AssetId = 98
	hat.Position.X = 5
	assert(outfit.clothes.Shirt == 21)
	assert(outfit.accessories[1].assetId == 31)
	expectFields(outfit.accessories[1].position, { 0, 0, 0 })
end

tests["액세서리가 없으면 빈 배열이다"] = function()
	local accessories = Outfit.fromDescription(fakeDescription({})).accessories
	assert(type(accessories) == "table" and next(accessories) == nil)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
