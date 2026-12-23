--!strict

local EXTRA_CARDS = 1

type Deps = { invoke: (name: string, ...any) -> any, changed: () -> () }

local FeedState = {}
FeedState.__index = FeedState

function FeedState.new(deps: Deps)
	return setmetatable({
		deps = deps,
		tab = "ALL",
		posts = {} :: { any },
		nextCursor = nil :: number?,
		isLoaded = false,
		loading = false,
		errorCode = nil :: string?,
		canLoadEndlessly = nil :: boolean?,
		version = 0,
	}, FeedState)
end

local function request(self: any): any
	if self.canLoadEndlessly == nil then
		local me = self.deps.invoke("GetMe")
		if not me.ok then
			return me
		end
		self.canLoadEndlessly = me.canLoadEndlessly
	end
	local requested, response
	repeat
		requested = self.version
		response = self.deps.invoke("GetFeed", { tab = self.tab, cursor = self.nextCursor })
	until requested == self.version
	return response
end

local function load(self: any)
	if self.loading then
		return
	end
	self.loading = true
	self.errorCode = nil
	self.deps.changed()
	local response = request(self)
	self.loading = false
	if response.ok then
		table.move(response.posts, 1, #response.posts, #self.posts + 1, self.posts)
		self.nextCursor = response.nextCursor
		self.isLoaded = true
	else
		self.errorCode = response.code
	end
	self.deps.changed()
end

function FeedState.select(self: any, tab: string)
	self.version += 1
	self.tab = tab
	self.posts = {}
	self.nextCursor = nil
	self.isLoaded = false
	self.errorCode = nil
	self.deps.changed()
	load(self)
end

function FeedState.loadMore(self: any)
	if not self.isLoaded or self.nextCursor then
		load(self)
	end
end

function FeedState.visibleRange(
	scrollY: number,
	viewHeight: number,
	cardHeight: number,
	count: number
): (number, number)
	local first = math.max(1, math.floor(scrollY / cardHeight) + 1 - EXTRA_CARDS)
	local last = math.min(count, math.ceil((scrollY + viewHeight) / cardHeight) + EXTRA_CARDS)
	return first, last
end

return FeedState
