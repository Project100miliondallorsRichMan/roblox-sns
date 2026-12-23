--!strict

local MAX_MODELS = 6

type Deps = { create: (outfit: any) -> any?, changed: () -> () }

local OutfitLoader = {}
OutfitLoader.__index = OutfitLoader

function OutfitLoader.new(deps: Deps)
	return setmetatable({
		deps = deps,
		wanted = {} :: { any },
		models = {} :: { [any]: any },
		failed = {} :: { [any]: boolean },
		loading = false,
	}, OutfitLoader)
end

local function nextPost(self: any): any?
	for _, post in self.wanted do
		if not self.models[post] and not self.failed[post] then
			return post
		end
	end
	return nil
end

local function removeUnwanted(self: any)
	for post, model in self.models do
		if not table.find(self.wanted, post) then
			model:Destroy()
			self.models[post] = nil
		end
	end
	for post in self.failed do
		if not table.find(self.wanted, post) then
			self.failed[post] = nil
		end
	end
end

function OutfitLoader.update(self: any, posts: { any })
	self.wanted = {}
	for _, post in posts do
		if post.type == "OUTFIT" and #self.wanted < MAX_MODELS then
			table.insert(self.wanted, post)
		end
	end
	removeUnwanted(self)
	if self.loading then
		return
	end
	self.loading = true
	local post = nextPost(self)
	while post do
		local model = self.deps.create(post.outfit)
		if table.find(self.wanted, post) then
			self.models[post] = model
			self.failed[post] = model == nil
			self.deps.changed()
		elseif model then
			model:Destroy()
		end
		post = nextPost(self)
	end
	self.loading = false
end

return OutfitLoader
