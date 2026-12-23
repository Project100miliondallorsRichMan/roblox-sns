--!strict

type Deps = { invoke: (name: string, ...any) -> any, changed: () -> (), userId: number }

local CommentState = {}
CommentState.__index = CommentState

function CommentState.new(deps: Deps)
	return setmetatable({
		deps = deps,
		post = nil :: any,
		comments = {} :: { any },
		nextCursor = nil :: number?,
		isLoaded = false,
		loading = false,
		saving = false,
		loadError = nil :: string?,
		submitError = nil :: string?,
		version = 0,
		deletedIds = {} :: { [number]: boolean },
		hiddenUserIds = {} :: { [number]: boolean },
	}, CommentState)
end

local function indexOf(comments: { any }, commentId: number): number?
	for index, comment in comments do
		if comment.id == commentId then
			return index
		end
	end
	return nil
end

local function load(self: any)
	if self.loading then
		return
	end
	self.loading = true
	self.loadError = nil
	self.deps.changed()
	local requested, response
	repeat
		requested = self.version
		response = self.deps.invoke("GetComments", self.post.id, self.nextCursor)
	until requested == self.version
	self.loading = false
	if response.ok then
		for _, comment in response.comments do
			local isRemoved = self.deletedIds[comment.id] or self.hiddenUserIds[comment.authorId]
			if not isRemoved and not indexOf(self.comments, comment.id) then
				table.insert(self.comments, comment)
			end
		end
		self.nextCursor = response.nextCursor
		self.isLoaded = true
	else
		self.loadError = response.code
	end
	self.deps.changed()
end

function CommentState.open(self: any, post: any)
	if not self.post or self.post.id ~= post.id then
		self.submitError = nil
	end
	self.version += 1
	self.post = post
	self.comments = {}
	self.nextCursor = nil
	self.isLoaded = false
	self.loadError = nil
	self.deps.changed()
	load(self)
end

function CommentState.loadMore(self: any)
	if not self.isLoaded or self.nextCursor then
		load(self)
	end
end

function CommentState.submit(self: any, text: string): boolean
	if self.saving then
		return false
	end
	local post = self.post
	self.saving = true
	self.submitError = nil
	self.deps.changed()
	local response = self.deps.invoke("CreateComment", post.id, text)
	self.saving = false
	local isOpen = self.post.id == post.id
	if response.ok then
		post.commentCount += 1
		if isOpen and not indexOf(self.comments, response.comment.id) then
			table.insert(self.comments, 1, response.comment)
		end
	elseif isOpen then
		self.submitError = response.code
	end
	self.deps.changed()
	return response.ok
end

function CommentState.delete(self: any, commentId: number): boolean
	local post = self.post
	if not self.deps.invoke("DeleteComment", commentId).ok then
		return false
	end
	self.deletedIds[commentId] = true
	post.commentCount -= 1
	local index = indexOf(self.comments, commentId)
	if index then
		table.remove(self.comments, index)
	end
	self.deps.changed()
	return true
end

function CommentState.setHidden(self: any, userId: number, hidden: boolean)
	self.hiddenUserIds[userId] = hidden
	if not hidden then
		return
	end
	local removed = false
	for index = #self.comments, 1, -1 do
		if self.comments[index].authorId == userId then
			table.remove(self.comments, index)
			removed = true
		end
	end
	if removed then
		self.deps.changed()
	end
end

function CommentState.canDelete(self: any, comment: any): boolean
	return comment.authorId == self.deps.userId or self.post.authorId == self.deps.userId
end

return CommentState
