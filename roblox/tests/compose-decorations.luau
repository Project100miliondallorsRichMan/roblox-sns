local fs = require("@lune/fs")
local luau = require("@lune/luau")

local function loadClient(name, environment)
	return luau.load(fs.readFile(`roblox/src/client/{name}.luau`), {
		debugName = name,
		environment = environment,
	})()
end

local Errors = loadClient("Errors")

local DECORATIONS = {
	{ type = "BACKGROUND", name = "SUNSET", requiredPoints = 50 },
	{ type = "BORDER", name = "SILVER", requiredPoints = 100 },
	{ type = "BACKGROUND", name = "NIGHT", requiredPoints = 200 },
	{ type = "BORDER", name = "GOLD", requiredPoints = 300 },
}

local function createObject(name, children)
	local object = { Name = name, Text = "", Visible = true, Interactable = true, BackgroundColor3 = name }
	local onActivated
	object.Activated = {
		Connect = function(_, callback)
			onActivated = callback
		end,
	}
	function object.IsA(_, className)
		return className == "GuiButton"
	end
	function object.FindFirstChild(_, childName)
		for _, child in children or {} do
			if child.Name == childName then
				return child
			end
		end
		return nil
	end
	function object.GetChildren()
		return children or {}
	end
	function object.press()
		if object.Visible and object.Interactable then
			onActivated()
		end
	end
	return object
end

local function setup()
	local state = { requestCount = 0, waiting = nil, posts = {}, postResponse = { ok = true, post = {} } }
	state.coral = createObject("CORAL")
	state.sunset = createObject("SUNSET", { createObject("Lock") })
	state.night = createObject("NIGHT", { createObject("Lock") })
	state.card = createObject("Card")
	state.closeButton = createObject("CloseButton")
	state.textTab = createObject("TextTab")
	state.captionInput = createObject("CaptionInput")
	state.errorLabel = createObject("ErrorLabel")
	state.submitButton = createObject("SubmitButton")
	local screen = createObject("Compose", {
		state.card,
		state.closeButton,
		state.textTab,
		state.captionInput,
		state.errorLabel,
		state.submitButton,
		createObject("OutfitTab"),
		createObject("RestrictedLabel"),
		createObject("Presets", { state.coral, state.sunset, state.night }),
	})
	local app = createObject("App", { screen })
	function app.GetDescendants()
		return {}
	end

	local remotes = {
		GetMe = function()
			return { ok = true, canShareContent = true }
		end,
		GetDecorations = function()
			state.requestCount += 1
			state.waiting = coroutine.running()
			return coroutine.yield()
		end,
		CreatePost = function(payload)
			table.insert(state.posts, payload)
			return state.postResponse
		end,
	}
	local modules = {
		Errors = Errors,
		PostForm = loadClient("PostForm"),
		Screens = loadClient("Screens"),
	}
	local compose = loadClient("Compose", {
		script = { Parent = { Errors = "Errors", PostForm = "PostForm", Screens = "Screens" } },
		require = function(name)
			return modules[name]
		end,
		task = {
			spawn = function(action)
				coroutine.wrap(action)()
			end,
		},
	}).start(app, {
		WaitForChild = function(_, name)
			return {
				InvokeServer = function(_, ...)
					return remotes[name](...)
				end,
			}
		end,
	})

	function state.open()
		compose.open()
		state.textTab.press()
	end
	function state.respond(response)
		local waiting = state.waiting
		state.waiting = nil
		assert(coroutine.resume(waiting, response))
	end
	function state.submit()
		state.captionInput.Text = "오늘의 하늘"
		state.submitButton.press()
	end
	return state
end

local function assertLocked(preset, locked)
	assert(preset:FindFirstChild("Lock").Visible == locked, `{preset.Name} 잠금 표시`)
	assert(preset.Interactable == not locked, `{preset.Name} 버튼`)
end

local tests = {}

tests["점수가 51이면 노을은 열리고 밤은 잠긴다"] = function()
	local state = setup()
	state.open()
	state.respond({ ok = true, points = 51, decorations = DECORATIONS })
	assertLocked(state.sunset, false)
	assertLocked(state.night, true)
	state.sunset.press()
	state.submit()
	assert(#state.posts == 1 and state.posts[1].bgPreset == "SUNSET")
end

tests["응답 전이나 실패하면 노을과 밤은 잠기고 코랄은 고를 수 있다"] = function()
	local state = setup()
	state.open()
	assertLocked(state.sunset, true)
	assertLocked(state.night, true)
	assert(state.coral.Interactable)
	state.coral.press()
	state.respond({ ok = false, code = "SERVER_ERROR" })
	assertLocked(state.sunset, true)
	assertLocked(state.night, true)
	assert(state.card.BackgroundColor3 == "CORAL")
	state.submit()
	assert(#state.posts == 1 and state.posts[1].bgPreset == "CORAL")
end

tests["잠긴 배경은 눌러도 선택이 바뀌지 않는다"] = function()
	local state = setup()
	state.open()
	state.respond({ ok = true, points = 0, decorations = DECORATIONS })
	state.coral.press()
	state.sunset.press()
	state.night.press()
	assert(state.card.BackgroundColor3 == "CORAL")
	state.submit()
	assert(#state.posts == 1 and state.posts[1].bgPreset == "CORAL")
end

tests["골라 둔 배경이 다시 잠기면 선택을 지운다"] = function()
	local state = setup()
	state.open()
	state.respond({ ok = true, points = 50, decorations = DECORATIONS })
	state.sunset.press()
	state.closeButton.press()
	state.open()
	state.respond({ ok = true, points = 49, decorations = DECORATIONS })
	assertLocked(state.sunset, true)
	assert(state.card.BackgroundColor3 == "Card")
	state.submit()
	assert(#state.posts == 0 and state.errorLabel.Text == Errors.messageFor("PRESET_REQUIRED"))
end

tests["점수가 모자라 올리지 못하면 정한 문구를 보여준다"] = function()
	assert(Errors.messageFor("DECORATION_LOCKED") == "점수가 모자라 아직 쓸 수 없어요.")
	local state = setup()
	state.open()
	state.respond({ ok = true, points = 50, decorations = DECORATIONS })
	state.sunset.press()
	state.postResponse = { ok = false, code = "DECORATION_LOCKED" }
	state.submit()
	assert(#state.posts == 1 and state.errorLabel.Text == "점수가 모자라 아직 쓸 수 없어요.")
end

tests["열 때마다 다시 부르지만 응답을 기다리는 중에는 한 번만 부른다"] = function()
	local state = setup()
	state.open()
	state.closeButton.press()
	state.open()
	assert(state.requestCount == 1)
	state.respond({ ok = true, points = 0, decorations = DECORATIONS })
	state.closeButton.press()
	state.open()
	assert(state.requestCount == 2)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
