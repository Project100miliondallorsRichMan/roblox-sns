--!strict

type Deps = { changed: () -> () }

local SummaryState = {}
SummaryState.__index = SummaryState

function SummaryState.new(deps: Deps)
	return setmetatable({ deps = deps, handle = nil :: string?, counts = {} :: { [string]: number } }, SummaryState)
end

function SummaryState.show(self: any, profile: any)
	self.handle = profile.handle
	self.counts = {
		postCount = profile.postCount,
		followerCount = profile.followerCount,
		followingCount = profile.followingCount,
	}
	self.deps.changed()
end

function SummaryState.add(self: any, name: string, amount: number)
	if self.handle then
		self.counts[name] = math.max(0, self.counts[name] + amount)
		self.deps.changed()
	end
end

function SummaryState.text(self: any): string
	local counts = self.counts
	return `글 {counts.postCount}  팔로워 {counts.followerCount}  팔로잉 {counts.followingCount}`
end

return SummaryState
