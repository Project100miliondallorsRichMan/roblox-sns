--!strict
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextService = game:GetService("TextService")

local Backend = require(script.Backend)
local Handle = require(script.Handle)
local Policy = require(script.Policy)
local Registration = require(script.Registration)

local registration = Registration.new({
	sync = function(player: Player)
		return Backend.request("POST", "/api/users/sync", player.UserId, {
			username = player.Name,
		})
	end,
	wait = task.wait,
	now = os.clock,
})

local policies = Registration.new({
	sync = function(player: Player)
		local succeeded, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
		if not succeeded then
			warn(`정책 확인 실패: {info}`)
		end
		return { ok = succeeded, data = info }
	end,
	wait = task.wait,
	now = os.clock,
})

local function accessFor(player: Player)
	return Policy.read(if player.Parent then policies:ensure(player) else { ok = false })
end

local handle = Handle.new({
	get = function(userId: number)
		return registration:get(userId)
	end,
	filter = function(text: string, userId: number)
		return TextService:FilterStringAsync(text, userId):GetNonChatStringForBroadcastAsync()
	end,
	save = function(player: Player, value: string)
		return Backend.request("PATCH", "/api/users/me/profile", player.UserId, { handle = value })
	end,
	now = os.clock,
})

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"

local getMe = Instance.new("RemoteFunction")
getMe.Name = "GetMe"
getMe.OnServerInvoke = function(player: Player)
	local result = if player.Parent then registration:ensure(player) else { ok = false, code = "SERVER_ERROR" }
	if result.ok then
		local access = accessFor(player)
		return {
			ok = true,
			handle = result.data.handle,
			canShareContent = access.canShareContent,
			canLoadEndlessly = access.canLoadEndlessly,
		}
	end
	return { ok = false, code = result.code }
end
getMe.Parent = remotes

local setHandle = Instance.new("RemoteFunction")
setHandle.Name = "SetHandle"
setHandle.OnServerInvoke = Policy.guard(function(player: Player)
	return accessFor(player).canShareContent
end, function(player: Player, value: any)
	local result = handle:set(player, value)
	if result.ok then
		return { ok = true, handle = result.data.handle }
	end
	return { ok = false, code = result.code }
end)
setHandle.Parent = remotes
remotes.Parent = ReplicatedStorage

local function onPlayerAdded(player: Player)
	task.spawn(policies.ensure, policies, player)
	registration:ensure(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player: Player)
	registration:remove(player.UserId)
	policies:remove(player.UserId)
	handle:remove(player.UserId)
end)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end
