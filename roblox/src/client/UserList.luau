--!strict

local Errors = require(script.Parent.Errors)

local REMOTE_TIMEOUT_SECONDS = 5
local TYPING_PAUSE_SECONDS = 0.5
local REQUEST_INTERVAL_SECONDS = 2.2

local UserList = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

function UserList.start(app: ScreenGui, remotes: Folder, openProfile: (handle: string) -> ()): ()
	local screen = app:FindFirstChild("UserList") :: any
	if not screen then
		return
	end
	local list = screen.List

	local query = ""
	local items: { any } = {}
	local loading = false
	local loadError: string? = nil
	local version = 0
	local sentAt = -math.huge

	local function render()
		screen.MoreButton.Text = if loading then "불러오는 중..." else loadError or "찾는 유저가 없어요"
		screen.MoreButton.Visible = query ~= "" and (loading or loadError ~= nil or #items == 0)
		screen.MoreButton.Interactable = not loading and loadError ~= nil
	end

	local function reset(newQuery: string)
		version += 1
		query = newQuery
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
		reset("")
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
		task.wait(math.max(delaySeconds, sentAt + REQUEST_INTERVAL_SECONDS - os.clock()))
		if requested ~= version then
			return
		end
		sentAt = os.clock()
		local response = invoke(remotes, "SearchUsers", query)
		if requested ~= version then
			return
		end
		loading = false
		if response.ok then
			for _, user in response.users do
				addItem(user)
			end
		else
			loadError = Errors.messageFor(response.code)
		end
		render()
	end

	local function search()
		if not screen.Visible then
			return
		end
		reset(screen.SearchInput.Text)
		if query ~= "" then
			load(TYPING_PAUSE_SECONDS)
		end
	end

	screen.Visible = false
	screen.TitleLabel.Text = "유저 검색"
	list.Template.Visible = false
	screen.SearchInput.ClearTextOnFocus = false
	screen.SearchInput:GetPropertyChangedSignal("Text"):Connect(search)
	for _, button in app:GetDescendants() do
		if button.Name == "SearchButton" and button:IsA("GuiButton") then
			button.Activated:Connect(function()
				reset("")
				screen.SearchInput.Text = ""
				screen.Visible = true
			end)
		end
	end
	screen.CloseButton.Activated:Connect(close)
	screen.MoreButton.Activated:Connect(function()
		if not loading and loadError then
			load(0)
		end
	end)
end

return UserList
