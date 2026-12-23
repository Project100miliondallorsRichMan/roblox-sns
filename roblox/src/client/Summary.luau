--!strict

local Players = game:GetService("Players")

local REMOTE_TIMEOUT_SECONDS = 5
local RETRY_DELAY_SECONDS = 10

local Summary = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false }
end

function Summary.start(app: ScreenGui, remotes: Folder): ()
	local rightPanel = (app:FindFirstChild("Content") :: any).RightPanel
	local onboarding = app:FindFirstChild("Onboarding") :: Frame
	local button = rightPanel:FindFirstChild("ProfileButton")
	if not button then
		return
	end
	local loading = false
	local loaded = false

	local function load()
		if loading or loaded or onboarding.Visible or not rightPanel.Visible then
			return
		end
		loading = true
		local me = invoke(remotes, "GetMe")
		local response = if me.ok and me.handle then invoke(remotes, "GetProfile", me.handle) else { ok = false }
		loading = false
		if not response.ok then
			task.delay(RETRY_DELAY_SECONDS, load)
			return
		end
		local profile = response.profile
		button.HandleLabel.Text = `@{profile.handle}`
		button.CountLabel.Text =
			`글 {profile.postCount}  팔로워 {profile.followerCount}  팔로잉 {profile.followingCount}`
		button.Visible = true
		loaded = true
	end

	button.Visible = false
	button.Avatar.Image = `rbxthumb://type=AvatarHeadShot&id={Players.LocalPlayer.UserId}&w=150&h=150`
	onboarding:GetPropertyChangedSignal("Visible"):Connect(load)
	rightPanel:GetPropertyChangedSignal("Visible"):Connect(load)
	task.spawn(load)
end

return Summary
