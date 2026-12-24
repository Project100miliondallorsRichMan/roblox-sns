--!strict

local EXTRA_CARDS = 1

type Deps = { invoke: (name: string, ...any) -> any, changed: () -> () }

local FeedState = {}
FeedState.__index = FeedState

function FeedState.new(deps: Deps)
	return setmetatable({
		deps = deps,
		tab = "ALL",
		topicId = nil :: number?,
		posts = {} :: { any },
		nextCursor = nil :: number?,
		isLoaded = false,
		loading = false,
		errorCode = nil :: string?,
		canLoadEndlessly = nil :: boolean?,
		version = 0,
		latestId = 0,
		seenId = 0,
		deletedIds = {} :: { [number]: boolean },
		hiddenUserIds = {} :: { [number]: boolean },
	}, FeedState)
end

local function indexOf(posts: { any }, postId: number): number?
	for index, post in posts do
		if post.id == postId then
			return index
		end
	end
	return nil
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
		response = self.deps.invoke("GetFeed", { tab = self.tab, topicId = self.topicId, cursor = self.nextCursor })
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
		for _, post in response.posts do
			if self.tab == "ALL" and not self.topicId then
				self.seenId = math.max(self.seenId, post.id)
			end
			local isRemoved = self.deletedIds[post.id] or self.hiddenUserIds[post.authorId]
			if not isRemoved and not indexOf(self.posts, post.id) then
				table.insert(self.posts, post)
			end
		end
		self.nextCursor = response.nextCursor
		self.isLoaded = true
	else
		self.errorCode = response.code
	end
	self.deps.changed()
end

function FeedState.select(self: any, tab: string, topicId: number?)
	self.version += 1
	if tab == "ALL" and not topicId then
		self.seenId = math.max(self.seenId, self.latestId)
	end
	self.tab = tab
	self.topicId = topicId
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

function FeedState.setLatest(self: any, latestId: number)
	self.latestId = latestId
	self.deps.changed()
end

function FeedState.hasNewPosts(self: any): boolean
	return self.isLoaded and self.tab == "ALL" and not self.topicId and self.latestId > self.seenId
end

function FeedState.add(self: any, post: any)
	self.seenId = math.max(self.seenId, post.id)
	local belongs = self.tab == "ALL" and (self.topicId == nil or post.topicId == self.topicId)
	if belongs and not indexOf(self.posts, post.id) then
		table.insert(self.posts, 1, post)
		self.deps.changed()
	end
end

function FeedState.delete(self: any, postId: number): boolean
	if not self.deps.invoke("DeletePost", postId).ok then
		return false
	end
	self.deletedIds[postId] = true
	local index = indexOf(self.posts, postId)
	if index then
		table.remove(self.posts, index)
		self.deps.changed()
	end
	return true
end

function FeedState.setHidden(self: any, userId: number, hidden: boolean)
	self.hiddenUserIds[userId] = hidden
	if not hidden then
		return
	end
	local removed = false
	for index = #self.posts, 1, -1 do
		if self.posts[index].authorId == userId then
			table.remove(self.posts, index)
			removed = true
		end
	end
	if removed then
		self.deps.changed()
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
