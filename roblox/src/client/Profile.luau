--!strict

local Errors = require(script.Parent.Errors)

local REMOTE_TIMEOUT_SECONDS = 5

local Profile = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

function Profile.start(app: ScreenGui, remotes: Folder): { open: (handle: string) -> () }?
	local screen = app:FindFirstChild("Profile") :: any
	if not screen then
		return nil
	end

	local targetHandle: string? = nil
	local myHandle: string? = nil
	local profile: any = nil
	local openCount = 0
	local loading = false
	local savingFollow = false
	local loadError: string? = nil

	local function render()
		local isMine = profile and profile.handle == myHandle
		screen.Avatar.Image = if profile then `rbxthumb://type=AvatarHeadShot&id={profile.userId}&w=150&h=150` else ""
		screen.HandleLabel.Text = if profile then `@{profile.handle}` else ""
		screen.BioLabel.Text = profile and profile.bio or ""
		screen.PostCount.Text = if profile then tostring(profile.postCount) else ""
		screen.FollowerCount.Text = if profile then tostring(profile.followerCount) else ""
		screen.FollowingCount.Text = if profile then tostring(profile.followingCount) else ""
		screen.EditButton.Visible = profile ~= nil and isMine
		screen.FollowButton.Visible = profile ~= nil and not isMine
		screen.FollowButton.Text = if profile and profile.isFollowing then "팔로잉" else "팔로우"
		screen.FollowButton.Interactable = not savingFollow
		screen.MoreButton.Text = if loading then "불러오는 중..." else loadError or ""
		screen.MoreButton.Visible = loading or loadError ~= nil
		screen.MoreButton.Interactable = not loading
	end

	local function requestProfile(): any
		local me = invoke(remotes, "GetMe")
		if not me.ok then
			return me
		end
		myHandle = me.handle
		targetHandle = targetHandle or me.handle
		if not targetHandle then
			return { ok = false, code = "CONTENT_SHARING_NOT_ALLOWED" }
		end
		return invoke(remotes, "GetProfile", targetHandle)
	end

	local function load()
		if loading or profile then
			return
		end
		loading = true
		loadError = nil
		render()
		local response, requestedOpen
		repeat
			requestedOpen = openCount
			response = requestProfile()
		until requestedOpen == openCount
		loading = false
		if response.ok then
			profile = response.profile
		else
			loadError = Errors.messageFor(response.code)
		end
		render()
	end

	local function open(handle: string?)
		openCount += 1
		targetHandle = handle
		profile = nil
		loadError = nil
		screen.Visible = true
		render()
		load()
	end

	local function toggleFollow()
		if savingFollow or not profile then
			return
		end
		local userId, following = profile.userId, not profile.isFollowing
		savingFollow = true
		render()
		local response = invoke(remotes, "SetFollow", userId, following)
		savingFollow = false
		local isShown = profile and profile.userId == userId
		if response.ok and isShown and profile.isFollowing ~= following then
			profile.isFollowing = following
			profile.followerCount += if following then 1 else -1
		end
		render()
		if not response.ok and isShown then
			screen.MoreButton.Text = Errors.messageFor(response.code)
			screen.MoreButton.Visible = true
		end
	end

	screen.Visible = false
	for _, button in app:GetDescendants() do
		if button.Name == "ProfileButton" and button:IsA("GuiButton") then
			button.Activated:Connect(function()
				open(nil)
			end)
		end
	end
	screen.CloseButton.Activated:Connect(function()
		screen.Visible = false
	end)
	screen.FollowButton.Activated:Connect(toggleFollow)
	screen.MoreButton.Activated:Connect(function()
		render()
		load()
	end)
	return { open = open }
end

return Profile
