local OutfitLoader = require("../src/client/OutfitLoader")

local function outfitPost(id)
	return { id = id, type = "OUTFIT", outfit = id }
end

local function setup()
	local context = { created = {}, destroyed = {}, fails = {}, changes = 0 }
	context.loader = OutfitLoader.new({
		create = function(outfit)
			table.insert(context.created, outfit)
			if context.pauses then
				coroutine.yield()
			end
			if context.fails[outfit] then
				return nil
			end
			return {
				Destroy = function()
					table.insert(context.destroyed, outfit)
				end,
			}
		end,
		changed = function()
			context.changes += 1
		end,
	})
	return context
end

local function start(context, posts)
	context.pauses = true
	local thread = coroutine.create(function()
		context.loader:update(posts)
	end)
	assert(coroutine.resume(thread))
	return thread
end

local function expectList(actual, expected)
	assert(table.concat(actual, " ") == expected, table.concat(actual, " "))
end

local tests = {}

tests["앞의 코디 글부터 하나씩 만든다"] = function()
	local context = setup()
	local first, second = outfitPost(1), outfitPost(2)
	local thread = start(context, { first, { id = 9, type = "TEXT_CARD" }, second })
	expectList(context.created, "1")
	assert(coroutine.resume(thread))
	expectList(context.created, "1 2")
	assert(context.loader.models[first] and not context.loader.models[second] and context.changes == 1)
	assert(coroutine.resume(thread))
	assert(context.loader.models[second] and context.changes == 2)
end

tests["만드는 중에 화면에서 벗어나면 버리고 다음 글을 만든다"] = function()
	local context = setup()
	local first, second = outfitPost(1), outfitPost(2)
	local thread = start(context, { first })
	context.loader:update({ second })
	assert(coroutine.resume(thread))
	expectList(context.destroyed, "1")
	expectList(context.created, "1 2")
	assert(coroutine.resume(thread))
	assert(context.loader.models[second] and not context.loader.models[first])
	assert(coroutine.status(thread) == "dead" and not context.loader.loading)
end

tests["보이는 모델은 다시 만들지 않고 벗어난 모델은 지운다"] = function()
	local context = setup()
	local first, second = outfitPost(1), outfitPost(2)
	context.loader:update({ first, second })
	context.loader:update({ second })
	expectList(context.created, "1 2")
	expectList(context.destroyed, "1")
	assert(context.loader.models[second] and not context.loader.models[first])
end

tests["코디 글이 많아도 앞의 6개까지만 만든다"] = function()
	local context = setup()
	local posts = {}
	for id = 1, 8 do
		table.insert(posts, outfitPost(id))
	end
	context.loader:update(posts)
	expectList(context.created, "1 2 3 4 5 6")
end

tests["실패한 글은 되풀이하지 않고 벗어났다가 돌아오면 다시 만든다"] = function()
	local context = setup()
	local post = outfitPost(1)
	context.fails[1] = true
	context.loader:update({ post })
	context.loader:update({ post })
	expectList(context.created, "1")
	assert(context.loader.failed[post] and context.changes == 1)
	context.loader:update({})
	assert(not context.loader.failed[post])
	context.fails[1] = nil
	context.loader:update({ post })
	assert(context.loader.models[post] and not context.loader.failed[post])
end

for name, test in tests do
	test()
	print("통과: " .. name)
end
