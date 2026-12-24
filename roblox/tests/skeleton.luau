local fs = require("@lune/fs")
local luau = require("@lune/luau")

local GRAY = "GRAY"

local function loadSkeleton(services)
	return luau.load(fs.readFile("roblox/src/client/Skeleton.luau"), {
		debugName = "Skeleton",
		environment = {
			Color3 = {
				fromRGB = function()
					return GRAY
				end,
			},
			Enum = { EasingStyle = {}, EasingDirection = {} },
			TweenInfo = { new = function() end },
			game = {
				GetService = function(_, name)
					return services[name]
				end,
			},
		},
	})()
end

local function createNode(className, properties, children)
	local node = table.clone(properties)
	node.children = children or {}
	function node:IsA(name)
		return name == className or (name == "GuiObject" and className ~= "UICorner")
	end
	function node:GetDescendants()
		local descendants = {}
		for _, child in self.children do
			table.insert(descendants, child)
			for _, descendant in child:GetDescendants() do
				table.insert(descendants, descendant)
			end
		end
		return descendants
	end
	function node:Clone()
		local copies = {}
		for name, child in self.children do
			copies[name] = child:Clone()
		end
		local current = {}
		for name in properties do
			current[name] = self[name]
		end
		return createNode(className, current, copies)
	end
	return node
end

local function createCard()
	local function shape(transparency, properties)
		local all = { BackgroundTransparency = transparency, BackgroundColor3 = "WHITE", Visible = true }
		for name, value in properties or {} do
			all[name] = value
		end
		return all
	end
	return createNode("Frame", shape(0), {
		Corner = createNode("UICorner", {}),
		Avatar = createNode("ImageLabel", shape(0, { Image = "avatar" })),
		Like = createNode("TextButton", shape(0.5, { Text = "♡ 0" })),
		Body = createNode("Frame", shape(1), {
			Caption = createNode("TextLabel", shape(1, { Text = "글" })),
			Delete = createNode("TextButton", shape(0, { Text = "삭제", Visible = false })),
			Viewport = createNode("ViewportFrame", shape(1)),
		}),
	})
end

local tests = {}

tests["화면을 채울 만큼 카드를 센다"] = function()
	local Skeleton = loadSkeleton({})
	assert(Skeleton.count(1000, 400) == 3)
	assert(Skeleton.count(300, 400) == 1)
	assert(Skeleton.count(1000, 0) == 0)
end

tests["글자와 이미지를 비우고 보이는 배경만 회색으로 바꾼다"] = function()
	local card = createCard()
	loadSkeleton({}).blank(card)
	local nodes = card.children
	local body = nodes.Body.children
	assert(nodes.Avatar.Image == "" and nodes.Like.Text == "" and body.Caption.Text == "")
	assert(card.BackgroundColor3 == GRAY)
	assert(nodes.Avatar.BackgroundColor3 == GRAY and nodes.Like.BackgroundColor3 == GRAY)
	assert(nodes.Body.BackgroundColor3 == "WHITE" and body.Caption.BackgroundColor3 == "WHITE")
end

tests["숨겨진 요소는 그대로 숨기고 ViewportFrame도 숨긴다"] = function()
	local card = createCard()
	loadSkeleton({}).blank(card)
	local body = card.children.Body.children
	assert(not body.Delete.Visible and not body.Viewport.Visible)
	assert(card.Visible and body.Caption.Visible)
end

tests["복제본만 바꾸고 원본 템플릿은 그대로 둔다"] = function()
	local template = createCard()
	local card = template:Clone()
	loadSkeleton({}).blank(card)
	assert(card.children.Like.Text == "" and card.BackgroundColor3 == GRAY)
	assert(template.children.Like.Text == "♡ 0" and template.children.Avatar.Image == "avatar")
	assert(template.BackgroundColor3 == "WHITE" and template.children.Body.children.Viewport.Visible)
end

tests["움직임 줄이기를 켜면 트윈을 만들지 않는다"] = function()
	local created = 0
	local TweenService = {}
	function TweenService:Create()
		created += 1
		return {}
	end
	loadSkeleton({ GuiService = { ReducedMotionEnabled = true }, TweenService = TweenService }).pulse(createCard())
	assert(created == 0)
end

for name, test in tests do
	test()
	print(`통과: {name}`)
end
