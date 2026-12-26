--!strict

local Errors = require(script.Parent.Errors)
local OutfitLoader = require(script.Parent.OutfitLoader)
local OutfitView = require(script.Parent.OutfitView)
local ProfileEdit = require(script.Parent.ProfileEdit)
local ProfileGrid = require(script.Parent.ProfileGrid)
local Screens = require(script.Parent.Screens)
local UserList = require(script.Parent.UserList)

local REMOTE_TIMEOUT_SECONDS = 5
local COLUMNS = ProfileGrid.COLUMNS
local DEFAULT_CELL_COLOR = Color3.fromRGB(128, 128, 128)
local BORDER_COLORS = {
	SILVER = Color3.fromRGB(192, 196, 204),
	GOLD = Color3.fromRGB(212, 175, 55),
}

local Profile = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

function Profile.start(
	app: ScreenGui,
	remotes: Folder,
	openMenu: ((target: any) -> ())?,
	summary: { show: (profile: any) -> (), add: (name: string, amount: number) -> () }?,
	unblock: ((userId: number) -> any)?
): { open: (handle: string) -> () }?
	local screen = app:FindFirstChild("Profile") :: any
	if not screen then
		return nil
	end
	local grid = screen.Grid :: any
	local menuButton = screen:FindFirstChild("MenuButton")
	local blocksButton = screen:FindFirstChild("BlocksButton")
	local compose = app:FindFirstChild("Compose")
	local presets = compose and compose:FindFirstChild("Presets")
	local outfitFrame = grid.Template:FindFirstChild("Outfit")
	local viewport = outfitFrame and outfitFrame:FindFirstChild("Viewport")
	local canShowOutfits = viewport ~= nil and viewport:FindFirstChild("WorldModel") ~= nil

	local targetHandle: string? = nil
	local myHandle: string? = nil
	local canLoadEndlessly = false
	local profile: any = nil
	local openCount = 0
	local loading = false
	local savingFollow = false
	local loadError: string? = nil
	local cells: { [number]: any } = {}
	local outfits: any
	local load: () -> ()

	local function createCell(post: any): any
		local cell = grid.Template:Clone()
		local preset = post.bgPreset and presets and presets:FindFirstChild(post.bgPreset) :: any
		cell.BackgroundColor3 = if preset then preset.BackgroundColor3 else DEFAULT_CELL_COLOR
		cell.Caption.Text = if post.type == "OUTFIT" then `코디\n{post.caption or ""}` else post.caption
		cell.Visible = true
		cell.Parent = grid
		return cell
	end

	local function updateOutfits(posts: { any }, first: number, last: number, cellSize: number)
		local centerRow = (grid.CanvasPosition.Y + grid.AbsoluteWindowSize.Y / 2) / cellSize - 0.5
		local indexes = {}
		if screen.Visible then
			for index = first, last do
				table.insert(indexes, index)
			end
		end
		table.sort(indexes, function(a, b)
			local distanceA = math.abs((a - 1) // COLUMNS - centerRow)
			local distanceB = math.abs((b - 1) // COLUMNS - centerRow)
			return if distanceA == distanceB then a < b else distanceA < distanceB
		end)
		local nearestPosts = {}
		for _, index in indexes do
			table.insert(nearestPosts, posts[index])
		end
		task.spawn(outfits.update, outfits, nearestPosts)
	end

	local function renderOutfit(cell: any, post: any)
		local model = outfits.models[post]
		cell.Caption.Visible = not model
		cell.Outfit.Visible = model ~= nil
		if model and not model:IsDescendantOf(cell) then
			OutfitView.place(cell.Outfit.Viewport, model)
		end
	end

	local function renderGrid()
		local posts = if profile then profile.posts else {}
		local cellSize = math.max(1, math.floor(grid.AbsoluteWindowSize.X / COLUMNS))
		grid.CanvasSize = UDim2.fromOffset(0, math.ceil(#posts / COLUMNS) * cellSize)
		local first, last =
			ProfileGrid.visibleRange(grid.CanvasPosition.Y, grid.AbsoluteWindowSize.Y, cellSize, #posts)
		if canShowOutfits then
			updateOutfits(posts, first, last, cellSize)
		end
		for index, cell in cells do
			if index < first or index > last then
				cell:Destroy()
				cells[index] = nil
			end
		end
		for index = first, last do
			local cell = cells[index] or createCell(posts[index])
			cells[index] = cell
			cell.Size = UDim2.fromOffset(cellSize, cellSize)
			cell.Position =
				UDim2.fromOffset((index - 1) % COLUMNS * cellSize, (index - 1) // COLUMNS * cellSize)
			if canShowOutfits then
				renderOutfit(cell, posts[index])
			end
		end
		local canLoad = canLoadEndlessly and screen.Visible and not loading and not loadError
		if canLoad and profile and profile.nextCursor and last >= #posts then
			task.spawn(load)
		end
	end

	local function render()
		local isMine = profile and profile.handle == myHandle
		screen.Avatar.Image = if profile then `rbxthumb://type=AvatarHeadShot&id={profile.userId}&w=150&h=150` else ""
		local borderColor = profile and BORDER_COLORS[profile.border]
		screen.Avatar.BorderStroke.Enabled = borderColor ~= nil
		if borderColor then
			screen.Avatar.BorderStroke.Color = borderColor
		end
		screen.HandleLabel.Text = if profile then `@{profile.handle}` else ""
		screen.BioLabel.Text = profile and profile.bio or ""
		screen.PostCount.Text = if profile then tostring(profile.postCount) else ""
		screen.FollowerCount.Text = if profile then tostring(profile.followerCount) else ""
		screen.FollowingCount.Text = if profile then tostring(profile.followingCount) else ""
		screen.EditButton.Visible = profile ~= nil and isMine
		screen.FollowButton.Visible = profile ~= nil and not isMine
		screen.FollowButton.Text = if profile and profile.isFollowing then "팔로잉" else "팔로우"
		screen.FollowButton.Interactable = not savingFollow
		if menuButton then
			menuButton.Visible = openMenu ~= nil and profile ~= nil and not isMine
		end
		if blocksButton then
			blocksButton.Visible = profile ~= nil and isMine
		end
		screen.MoreButton.Text = if loading then "불러오는 중..." else loadError or "더 보기"
		screen.MoreButton.Visible = loading
			or loadError ~= nil
			or (profile ~= nil and profile.nextCursor ~= nil and not canLoadEndlessly)
		screen.MoreButton.Interactable = not loading
		renderGrid()
	end

	local function requestPage(): any
		if not profile then
			local me = invoke(remotes, "GetMe")
			if not me.ok then
				return me
			end
			myHandle = me.handle
			canLoadEndlessly = me.canLoadEndlessly
			targetHandle = targetHandle or me.handle
			if not targetHandle then
				return { ok = false, code = "CONTENT_SHARING_NOT_ALLOWED" }
			end
		end
		return invoke(remotes, "GetProfile", targetHandle, profile and profile.nextCursor)
	end

	function load()
		if loading or (profile and not profile.nextCursor) then
			return
		end
		loading = true
		loadError = nil
		render()
		local response, requestedOpen
		repeat
			requestedOpen = openCount
			response = requestPage()
		until requestedOpen == openCount
		loading = false
		if not response.ok then
			loadError = Errors.messageFor(response.code)
		elseif profile then
			table.move(response.profile.posts, 1, #response.profile.posts, #profile.posts + 1, profile.posts)
			profile.nextCursor = response.profile.nextCursor
		else
			profile = response.profile
			if summary and profile.handle == myHandle then
				summary.show(profile)
			end
		end
		render()
	end

	local function open(handle: string?)
		openCount += 1
		targetHandle = handle
		profile = nil
		loadError = nil
		grid.CanvasPosition = Vector2.zero
		Screens.show(app, "Profile")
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
		if response.ok and summary then
			summary.add("followingCount", if following then 1 else -1)
		end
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

	outfits = OutfitLoader.new({ create = OutfitView.create, changed = renderGrid })

	screen.Visible = false
	grid.Template.Visible = false
	screen:GetPropertyChangedSignal("Visible"):Connect(renderGrid)
	grid:GetPropertyChangedSignal("CanvasPosition"):Connect(renderGrid)
	grid:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(renderGrid)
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
	if menuButton then
		menuButton.Visible = false
		menuButton.Activated:Connect(function()
			if openMenu and profile then
				openMenu({ type = "USER", id = profile.userId, userId = profile.userId, handle = profile.handle })
			end
		end)
	end
	screen.MoreButton.Activated:Connect(function()
		render()
		load()
	end)
	ProfileEdit.start(app, remotes, function()
		if targetHandle == nil or targetHandle == myHandle then
			open(nil)
		end
	end)
	local userList = UserList.start(app, remotes, open, unblock)
	local function connectList(buttonName: string, openList: (userId: number) -> ())
		local button = screen:FindFirstChild(buttonName, true)
		if button then
			button.Activated:Connect(function()
				if profile then
					openList(profile.userId)
				end
			end)
		end
	end
	if userList then
		connectList("FollowersButton", userList.openFollowers)
		connectList("FollowingButton", userList.openFollowing)
		connectList("BlocksButton", userList.openBlocks)
	end
	return { open = open }
end

return Profile
