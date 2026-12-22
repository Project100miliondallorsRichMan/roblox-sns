--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Backend = require(script.Backend)
local Registration = require(script.Registration)

local registration = Registration.new({
	sync = function(player: Player)
		return Backend.request("POST", "/api/users/sync", player.UserId, {
			username = player.Name,
			displayName = player.DisplayName,
		})
	end,
	wait = task.wait,
	now = os.clock,
})

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"

local getMe = Instance.new("RemoteFunction")
getMe.Name = "GetMe"
getMe.OnServerInvoke = function(player: Player)
	local result = if player.Parent then registration:ensure(player) else { ok = false, code = "SERVER_ERROR" }
	if result.ok then
		return { ok = true, handle = result.data.handle }
	end
	return { ok = false, code = result.code }
end
getMe.Parent = remotes
remotes.Parent = ReplicatedStorage

Players.PlayerAdded:Connect(function(player: Player)
	registration:ensure(player)
end)
Players.PlayerRemoving:Connect(function(player: Player)
	registration:remove(player.UserId)
end)
for _, player in Players:GetPlayers() do
	task.spawn(registration.ensure, registration, player)
end
