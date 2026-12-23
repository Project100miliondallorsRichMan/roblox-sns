local fs = require("@lune/fs")
local luau = require("@lune/luau")

local SOURCE = fs.readFile("roblox/src/client/DeleteButton.luau")

local function setup()
	local state = { time = 100, delayed = {} }
	local DeleteButton = luau.load(SOURCE, {
		debugName = "DeleteButton",
		environment = {
			os = {
				clock = function()
					return state.time
				end,
			},
			task = {
				delay = function(seconds, callback)
					table.insert(state.delayed, { at = state.time + seconds, callback = callback })
				end,
			},
		},
	})()

	function state.advance(seconds)
		state.time += seconds
		local waiting = state.delayed
		state.delayed = {}
		for _, entry in waiting do
			if entry.at <= state.time then
				entry.callback()
			else
				table.insert(state.delayed, entry)
			end
		end
	end

	function state.createButton(delete)
		local button = { Text = "삭제", Interactable = true, deletes = 0 }
		local onActivated
		button.Activated = {
			Connect = function(_, callback)
				onActivated = callback
			end,
		}
		function button.press()
			if button.Interactable then
				onActivated()
			end
		end
		DeleteButton.connect(button, function()
			button.deletes += 1
			return delete == nil or delete(button)
		end)
		return button
	end

	return state
end

local tests = {}

tests["두 번 눌러야 삭제하고 삭제 중에는 확인 시간이 지나도 문구가 그대로다"] = function()
	local state = setup()
	local button = state.createButton(function(button)
		assert(button.Text == "삭제 중..." and not button.Interactable)
		state.advance(3)
		assert(button.Text == "삭제 중...")
		return true
	end)
	button.press()
	assert(button.Text == "정말 삭제할까요?" and button.deletes == 0)
	button.press()
	assert(button.deletes == 1)
end

tests["3초가 지나면 되돌아가고 다시 확인을 거쳐야 삭제한다"] = function()
	local state = setup()
	local button = state.createButton()
	button.press()
	state.advance(2.9)
	assert(button.Text == "정말 삭제할까요?")
	state.advance(0.1)
	assert(button.Text == "삭제")
	button.press()
	assert(button.Text == "정말 삭제할까요?" and button.deletes == 0)
	button.press()
	assert(button.deletes == 1)
end

tests["삭제에 성공하면 1초 동안 다른 버튼도 무시하고 1초 뒤에는 된다"] = function()
	local state = setup()
	local first = state.createButton()
	local second = state.createButton()
	first.press()
	first.press()
	assert(first.deletes == 1)
	state.advance(0.9)
	second.press()
	assert(second.Text == "삭제" and second.deletes == 0)
	state.advance(1)
	second.press()
	assert(second.Text == "정말 삭제할까요?")
	second.press()
	assert(second.deletes == 1)
end

tests["삭제 뒤 0.33초 간격으로 열 번 눌러도 다음 버튼은 그대로고 1초 쉬면 된다"] = function()
	local state = setup()
	local first = state.createButton()
	local second = state.createButton()
	first.press()
	first.press()
	for _ = 1, 10 do
		state.advance(0.33)
		second.press()
		assert(second.Text == "삭제" and second.deletes == 0)
	end
	state.advance(1)
	second.press()
	assert(second.Text == "정말 삭제할까요?")
end

tests["실패하면 다른 버튼을 막지 않는다"] = function()
	local state = setup()
	local failing = state.createButton(function()
		return false
	end)
	local other = state.createButton()
	failing.press()
	failing.press()
	assert(failing.Text == "삭제하지 못했어요" and failing.Interactable)
	other.press()
	other.press()
	assert(other.deletes == 1)
end

tests["실패한 뒤 다시 확인하면 이전 확인의 3초에 풀리지 않고 삭제한다"] = function()
	local state = setup()
	local button = state.createButton(function(button)
		return button.deletes == 2
	end)
	button.press()
	state.advance(1)
	button.press()
	state.advance(1)
	button.press()
	state.advance(1)
	assert(button.Text == "정말 삭제할까요?" and button.deletes == 1)
	button.press()
	assert(button.deletes == 2)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
