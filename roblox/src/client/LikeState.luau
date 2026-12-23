--!strict

type Deps = { invoke: (name: string, ...any) -> any, changed: () -> () }

local LikeState = {}
LikeState.__index = LikeState

function LikeState.new(deps: Deps)
	return setmetatable({
		deps = deps,
		errors = {} :: { [any]: string },
		sending = {} :: { [any]: boolean },
	}, LikeState)
end

local function setLiked(post: any, liked: boolean)
	if post.liked ~= liked then
		post.liked = liked
		post.likeCount += if liked then 1 else -1
	end
end

function LikeState.toggle(self: any, post: any)
	local accepted = post.liked
	self.errors[post] = nil
	setLiked(post, not post.liked)
	self.deps.changed()
	if self.sending[post] then
		return
	end
	self.sending[post] = true
	while post.liked ~= accepted do
		local liked = post.liked
		local response = self.deps.invoke("SetLike", post.id, liked)
		if response.ok then
			accepted = liked
		else
			setLiked(post, accepted)
			self.errors[post] = response.code
			self.deps.changed()
		end
	end
	self.sending[post] = nil
end

return LikeState
