local Registration = require("../src/server/Registration")

local PLAYER = { UserId = 7 }
local SUCCESS = { ok = true, data = { handle = "minsu_01", hiddenUserIds = { 3 } } }
local FAILURE = { ok = false, code = "SERVER_ERROR" }

local function setup(results)
	local state = { calls = 0, waits = {}, time = 0 }
	state.registration = Registration.new({
		sync = function()
			state.calls += 1
			coroutine.yield()
			return results[state.calls]
		end,
		wait = function(seconds)
			if seconds >= 1 then
				table.insert(state.waits, seconds)
				state.time += seconds
			end
			coroutine.yield()
		end,
		now = function()
			return state.time
		end,
	})
	return state
end

local function start(state)
	local run = {}
	run.thread = coroutine.create(function()
		run.result = state.registration:ensure(PLAYER)
	end)
	assert(coroutine.resume(run.thread))
	return run
end

local function finish(...)
	local runs = { ... }
	for _ = 1, 100 do
		for _, run in runs do
			if coroutine.status(run.thread) ~= "dead" then
				assert(coroutine.resume(run.thread))
			end
		end
	end
	for _, run in runs do
		assert(run.result, "끝나지 않은 호출이 있음")
	end
	return runs[1].result
end

local tests = {}

tests["겹친 호출은 API를 한 번만 부르고 결과가 같다"] = function()
	local state = setup({ SUCCESS })
	local first, second = start(state), start(state)
	finish(first, second)
	assert(state.calls == 1)
	assert(first.result.data == second.result.data)
	assert(first.result.data.handle == "minsu_01")
end

tests["두 번 실패하면 2초, 4초 쉬고 성공한다"] = function()
	local state = setup({ FAILURE, FAILURE, SUCCESS })
	assert(finish(start(state)).ok)
	assert(state.calls == 3)
	assert(table.concat(state.waits, ",") == "2,4")
end

tests["세 번 실패하면 10초 동안 다시 부르지 않는다"] = function()
	local state = setup({ FAILURE, FAILURE, FAILURE, SUCCESS })
	assert(finish(start(state)).code == "SERVER_ERROR")
	state.time += 9
	assert(finish(start(state)).code == "SERVER_ERROR")
	assert(state.calls == 3)
	state.time += 1
	assert(finish(start(state)).ok)
	assert(state.calls == 4)
end

tests["성공한 뒤에는 저장된 결과를 쓴다"] = function()
	local state = setup({ SUCCESS })
	finish(start(state))
	assert(finish(start(state)).data.handle == "minsu_01")
	assert(state.calls == 1)
	assert(state.registration:get(PLAYER.UserId).hiddenUserIds[1] == 3)
end

tests["등록 중에 나간 유저의 정보는 남지 않는다"] = function()
	local state = setup({ SUCCESS })
	local run = start(state)
	state.registration:remove(PLAYER.UserId)
	finish(run)
	assert(state.registration:get(PLAYER.UserId) == nil)
end

tests["재시도를 기다리는 동안 나간 유저는 다시 등록하지 않는다"] = function()
	local state = setup({ FAILURE, SUCCESS })
	local run = start(state)
	assert(coroutine.resume(run.thread))
	state.registration:remove(PLAYER.UserId)
	finish(run)
	assert(state.calls == 1)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
