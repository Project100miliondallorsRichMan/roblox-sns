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
			assert(state.budget:acquire(false))
		end
	end
	return state
end

local tests = {}

tests["400회 미만이면 기다리지 않는다"] = function()
	local state = setup()
	state.fill(398)
	assert(state.budget:acquire(true))
	assert(state.budget:acquire(false))
	assert(state.waits == 0 and state.budget:count() == 400)
end

tests["400회부터 조회가 기다리는 동안 작성은 바로 통과한다"] = function()
	local state = setup()
	state.fill(400)
	local written = 0
	state.onWait = function()
		local before = state.waits
		assert(state.budget:acquire(false))
		assert(state.waits == before)
		written += 1
	end
	assert(not state.budget:acquire(true))
	assert(written == 10 and state.budget:count() == 410)
end

tests["60초가 지난 기록은 빠지고 기다리던 조회가 통과한다"] = function()
	local state = setup()
	state.fill(1)
	state.time = 1
	state.fill(399)
	state.time = 55
	assert(state.budget:acquire(true))
	assert(state.time == 60 and state.budget:count() == 400)
end

tests["10초를 기다려도 자리가 없으면 거부하고 세지 않는다"] = function()
	local state = setup()
	state.fill(400)
	assert(not state.budget:acquire(true))
	assert(state.time == 10 and state.budget:count() == 400)
end

tests["500회면 작성도 기다리지 않고 거부한다"] = function()
	local state = setup()
	state.fill(500)
	assert(not state.budget:acquire(false))
	assert(state.waits == 0 and state.budget:count() == 500)
	state.time = 60
	assert(state.budget:acquire(false))
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
