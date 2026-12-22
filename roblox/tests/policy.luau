local Policy = require("../src/server/Policy")

local tests = {}

tests["두 값이 모두 true이면 둘 다 허용한다"] = function()
	local access = Policy.read({
		ok = true,
		data = { IsContentSharingAllowed = true, IsEndlessContentLoadAllowed = true },
	})
	assert(access.canShareContent == true and access.canLoadEndlessly == true)
end

tests["한 값만 false이면 그 값만 제한한다"] = function()
	local sharing = Policy.read({
		ok = true,
		data = { IsContentSharingAllowed = false, IsEndlessContentLoadAllowed = true },
	})
	assert(sharing.canShareContent == false and sharing.canLoadEndlessly == true)
	local loading = Policy.read({
		ok = true,
		data = { IsContentSharingAllowed = true, IsEndlessContentLoadAllowed = false },
	})
	assert(loading.canShareContent == true and loading.canLoadEndlessly == false)
end

tests["확인에 실패하거나 값이 없으면 둘 다 제한한다"] = function()
	for _, result in { { ok = false }, { ok = false, data = "오류" }, { ok = true, data = {} } } do
		local access = Policy.read(result)
		assert(access.canShareContent == false and access.canLoadEndlessly == false)
	end
end

tests["제한된 유저의 요청은 처리 함수를 부르지 않고 거부한다"] = function()
	local called = false
	local guarded = Policy.guard(function()
		return false
	end, function()
		called = true
		return { ok = true }
	end)
	local result = guarded({ UserId = 1 }, "minsu_01")
	assert(result.ok == false and result.code == "CONTENT_SHARING_NOT_ALLOWED")
	assert(not called)
end

tests["허용된 유저의 요청은 값과 결과를 그대로 전달한다"] = function()
	local player = { UserId = 1 }
	local expected = { ok = true }
	local checked, received
	local guarded = Policy.guard(function(target)
		checked = target
		return true
	end, function(...)
		received = table.pack(...)
		return expected
	end)
	assert(guarded(player, 101, nil, true) == expected)
	assert(checked == player and received.n == 4)
	assert(received[1] == player and received[2] == 101 and received[3] == nil and received[4] == true)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
