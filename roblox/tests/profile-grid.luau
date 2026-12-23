local ProfileGrid = require("../src/client/ProfileGrid")

local function expectRange(expectedFirst, expectedLast, ...)
	local first, last = ProfileGrid.visibleRange(...)
	assert(first == expectedFirst and last == expectedLast, `{first}~{last}, 기대값 {expectedFirst}~{expectedLast}`)
end

local tests = {}

tests["맨 위에서는 첫 줄부터 보이는 줄과 아래 한 줄을 만든다"] = function()
	expectRange(1, 9, 0, 200, 100, 60)
end

tests["가운데에서는 보이는 줄에 위아래 한 줄씩만 더한다"] = function()
	expectRange(13, 24, 500, 200, 100, 60)
	expectRange(13, 27, 550, 200, 100, 60)
end

tests["끝에서는 마지막 게시물을 넘지 않는다"] = function()
	expectRange(4, 11, 200, 200, 100, 11)
end

tests["게시물이 없으면 빈 범위다"] = function()
	expectRange(1, 0, 0, 200, 100, 0)
	expectRange(1, 0, 500, 200, 100, 0)
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
