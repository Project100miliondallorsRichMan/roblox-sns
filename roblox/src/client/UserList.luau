--!strict

local Errors = require(script.Parent.Errors)
local Screens = require(script.Parent.Screens)

local REMOTE_TIMEOUT_SECONDS = 5
local TYPING_PAUSE_SECONDS = 0.5
local REQUEST_INTERVAL_SECONDS = 2.2
local TITLES = { SearchUsers = "유저 검색", GetFollowers = "팔로워", GetFollowing = "팔로잉" }

local UserList = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

function UserList.start(
	app: ScreenGui,
	remotes: Folder,
	openProfile: (handle: string) -> ()
): { openFollowers: (userId: number) -> (), openFollowing: (userId: number) -> () }?
	local screen = app:FindFirstChild("UserList") :: any
	if not screen then
		return nil
	end
	local list = screen.List

	local remoteName = "SearchUsers"
	local target: any = nil
	local items: { any } = {}
	local nextCursor: number? = nil
	local loading = false
	local loadError: string? = nil
	local version = 0
	local sentAt: { [string]: number } = {}

	local function render()
		local isSearch = remoteName == "SearchUsers"
		local emptyText = if isSearch then "찾는 유저가 없어요" else "아직 없어요"
		screen.TitleLabel.Text = TITLES[remoteName]
		screen.SearchInput.Visible = isSearch
		screen.MoreButton.Text = if loading
			then "불러오는 중..."
			else loadError or (if nextCursor then "더 보기" else emptyText)
		screen.MoreButton.Visible = target ~= nil and (loading or loadError ~= nil or nextCursor ~= nil or #items == 0)
		screen.MoreButton.Interactable = not loading and (loadError ~= nil or nextCursor ~= nil)
	end

	local function reset(newRemoteName: string, newTarget: any)
		version += 1
		remoteName = newRemoteName
		target = newTarget
		nextCursor = nil
		loading = false
		loadError = nil
		for _, item in items do
			item:Destroy()
		end
		table.clear(items)
		list.CanvasPosition = Vector2.zero
		render()
	end

	local function close()
		screen.Visible = false
		reset(remoteName, nil)
	end

	local function addItem(user: any)
		local item = list.Template:Clone()
		item.LayoutOrder = #items + 1
		item.Avatar.Image = `rbxthumb://type=AvatarHeadShot&id={user.userId}&w=150&h=150`
		item.HandleLabel.Text = `@{user.handle}`
		item.Visible = true
		item.Activated:Connect(function()
			close()
			openProfile(user.handle)
		end)
		item.Parent = list
		table.insert(items, item)
	end

	local function load(delaySeconds: number)
		local requested = version
		loading = true
		loadError = nil
		render()
		local allowedAt = (sentAt[remoteName] or -math.huge) + REQUEST_INTERVAL_SECONDS
		task.wait(math.max(delaySeconds, allowedAt - os.clock()))
		if requested ~= version then
			return
		end
		sentAt[remoteName] = os.clock()
		local response = invoke(remotes, remoteName, target, nextCursor)
		if requested ~= version then
			return
		end
		loading = false
		if response.ok then
			nextCursor = response.nextCursor
			for _, user in response.users do
				addItem(user)
			end
		else
			loadError = Errors.messageFor(response.code)
		end
		render()
	end

	local function search()
		if not screen.Visible or remoteName ~= "SearchUsers" then
			return
		end
		local query = screen.SearchInput.Text
		reset("SearchUsers", if query ~= "" then query else nil)
		if target then
			load(TYPING_PAUSE_SECONDS)
		end
	end

	local function openList(listRemoteName: string, userId: number)
		reset(listRemoteName, userId)
		Screens.show(app, "UserList")
		load(0)
	end

	screen.Visible = false
	list.Template.Visible = false
	screen.SearchInput.ClearTextOnFocus = false
	screen.SearchInput:GetPropertyChangedSignal("Text"):Connect(search)
	for _, button in app:GetDescendants() do
		if button.Name == "SearchButton" and button:IsA("GuiButton") then
			button.Activated:Connect(function()
				reset("SearchUsers", nil)
				screen.SearchInput.Text = ""
				Screens.show(app, "UserList")
			end)
		end
	end
	screen.CloseButton.Activated:Connect(function()
		close()
		if remoteName ~= "SearchUsers" then
			Screens.show(app, "Profile")
		end
	end)
	screen.MoreButton.Activated:Connect(function()
		if not loading and (loadError or nextCursor) then
			load(0)
		end
	end)
	return {
		openFollowers = function(userId: number)
			openList("GetFollowers", userId)
		end,
		openFollowing = function(userId: number)
			openList("GetFollowing", userId)
		end,
	}
end

return UserList
