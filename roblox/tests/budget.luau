local Budget = require("../src/server/Budget")

local function setup()
	local state = { time = 0, waits = 0 }
	state.budget = Budget.new({
		wait = function(seconds)
			state.waits += 1
			if state.onWait then
				state.onWait()
			end
			state.time += seconds
		end,
		now = function()
			return state.time
		end,
	})
	function state.fill(count)
		for _ = 1, count do
			assert(state.budget:acquire(0, false))
		end
	end
	return state
end

local tests = {}

tests["400회 미만이면 기다리지 않는다"] = function()
	local state = setup()
	state.fill(398)
	assert(state.budget:acquire(0, true))
	assert(state.budget:acquire(0, false))
	assert(state.waits == 0 and state.budget:count() == 400)
end

tests["400회부터 조회가 기다리는 동안 작성은 바로 통과한다"] = function()
	local state = setup()
	state.fill(400)
	local written = 0
	state.onWait = function()
		local before = state.waits
		assert(state.budget:acquire(0, false))
		assert(state.waits == before)
		written += 1
	end
	assert(not state.budget:acquire(0, true))
	assert(written == 10 and state.budget:count() == 410)
end

tests["60초가 지난 기록은 빠지고 기다리던 조회가 통과한다"] = function()
	local state = setup()
	state.fill(1)
	state.time = 1
	state.fill(399)
	state.time = 55
	assert(state.budget:acquire(0, true))
	assert(state.time == 60 and state.budget:count() == 400)
end

tests["10초를 기다려도 자리가 없으면 거부하고 세지 않는다"] = function()
	local state = setup()
	state.fill(400)
	assert(not state.budget:acquire(0, true))
	assert(state.time == 10 and state.budget:count() == 400)
end

tests["500회면 작성도 기다리지 않고 거부한다"] = function()
	local state = setup()
	state.fill(500)
	assert(not state.budget:acquire(0, false))
	assert(state.waits == 0 and state.budget:count() == 500)
	state.time = 60
	assert(state.budget:acquire(0, false))
end

tests["한 유저의 61번째 요청은 기다리지 않고 거부하고 세지 않으며 다른 유저는 통과한다"] = function()
	for _, canWait in { true, false } do
		local state = setup()
		for _ = 1, 60 do
			assert(state.budget:acquire(7, canWait))
		end
		assert(not state.budget:acquire(7, canWait))
		assert(state.waits == 0 and state.budget:count() == 60)
		assert(state.budget:acquire(8, canWait))
		state.fill(339)
		assert(not state.budget:acquire(7, canWait))
		assert(state.waits == 0 and state.budget:count() == 400)
	end
end

tests["60초가 지나면 한도를 넘긴 유저가 다시 통과한다"] = function()
	local state = setup()
	for _ = 1, 60 do
		assert(state.budget:acquire(7, false))
	end
	state.time = 59.9
	assert(not state.budget:acquire(7, false))
	state.time = 60
	assert(state.budget:acquire(7, false))
	assert(state.budget:count() == 1)
end

tests["여러 유저의 요청인 userId 0은 60회를 넘어도 통과한다"] = function()
	local state = setup()
	state.fill(61)
	assert(state.budget:acquire(0, true))
	assert(state.waits == 0 and state.budget:count() == 62)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
