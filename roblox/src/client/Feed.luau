--!strict

local Players = game:GetService("Players")

local DeleteButton = require(script.Parent.DeleteButton)
local Errors = require(script.Parent.Errors)
local FeedState = require(script.Parent.FeedState)
local LikeState = require(script.Parent.LikeState)
local OutfitLoader = require(script.Parent.OutfitLoader)
local OutfitView = require(script.Parent.OutfitView)
local Skeleton = require(script.Parent.Skeleton)

local REMOTE_TIMEOUT_SECONDS = 5
local NEW_POSTS_MARGIN = UDim.new(0, 8)
local DEFAULT_CARD_COLOR = Color3.fromRGB(128, 128, 128)
local DARK_TEXT_COLOR = Color3.fromRGB(26, 26, 26)
local EMPTY_TOPIC_MESSAGE = "아직 참여한 글이 없어요"
local EMPTY_MESSAGES = {
	ALL = "아직 올라온 글이 없어요",
	FOLLOWING = "팔로우한 유저의 글이 아직 없어요",
}

local Feed = {}

local function textColorOn(background: Color3): Color3
	local brightness = background.R * 0.299 + background.G * 0.587 + background.B * 0.114
	return if brightness > 0.5 then DARK_TEXT_COLOR else Color3.new(1, 1, 1)
end

function Feed.start(
	app: ScreenGui,
	remotes: Folder,
	openProfile: ((handle: string) -> ())?,
	openComments: ((post: any, changed: () -> ()) -> ())?,
	openMenu: ((target: any) -> ())?,
	onDeleted: (() -> ())?
): {
	add: (post: any) -> (),
	retry: () -> (),
	showTopic: (topicId: number) -> (),
	setHidden: (userId: number, hidden: boolean) -> (),
}?
	local screen = (app:FindFirstChild("Content") :: any).Feed
	local list = screen:FindFirstChild("List")
	if not list then
		return nil
	end
	local compose = app:FindFirstChild("Compose")
	local presets = compose and compose:FindFirstChild("Presets")
	local tabs = { ALL = screen.AllTab, FOLLOWING = screen.FollowingTab }
	local moreButton = list.MoreButton
	local newPostsButton = screen:FindFirstChild("NewPostsButton")
	local cards: { [any]: any } = {}
	local skeletons: { any } = {}
	local canShowOutfits = list.Template.Body:FindFirstChild("Outfit") ~= nil
	local hasReactions = list.Template:FindFirstChild("Reactions") ~= nil
	local state: any
	local likes: any
	local outfits: any
	local render: () -> ()

	local function invoke(name: string, ...: any): any
		local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
		if not remote then
			return { ok = false, code = "SERVER_ERROR" }
		end
		local succeeded, response = pcall(remote.InvokeServer, remote, ...)
		return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
	end

	local function createCard(post: any): any
		local card = list.Template:Clone()
		local preset = post.bgPreset and presets and presets:FindFirstChild(post.bgPreset) :: any
		local color = if preset then preset.BackgroundColor3 else DEFAULT_CARD_COLOR
		card.Avatar.Image = `rbxthumb://type=AvatarHeadShot&id={post.authorId}&w=150&h=150`
		card.HandleButton.Text = `@{post.authorHandle}`
		card.HandleButton.Activated:Connect(function()
			if openProfile then
				openProfile(post.authorHandle)
			end
		end)
		card.Body.BackgroundColor3 = color
		card.Body.Caption.TextColor3 = textColorOn(color)
		card.Body.Caption.Text = if post.type == "OUTFIT" then `코디\n{post.caption or ""}` else post.caption or ""
		if canShowOutfits and post.type == "OUTFIT" then
			card.Body.Caption.Visible = false
			card.Body.Outfit.Caption.Text = post.caption or ""
			card.Body.Outfit.Visible = true
		end
		if post.authorId == Players.LocalPlayer.UserId then
			card.DeleteButton.Visible = true
			DeleteButton.connect(card.DeleteButton, function()
				local deleted = state:delete(post.id)
				if deleted and onDeleted then
					onDeleted()
				end
				return deleted
			end)
		end
		local menuButton = card:FindFirstChild("MenuButton")
		if menuButton then
			menuButton.Visible = openMenu ~= nil and post.authorId ~= Players.LocalPlayer.UserId
			menuButton.Activated:Connect(function()
				if openMenu then
					openMenu({ type = "POST", id = post.id, userId = post.authorId, handle = post.authorHandle })
				end
			end)
		end
		if hasReactions then
			card.Reactions.LikeButton.Activated:Connect(function()
				likes:toggle(post)
			end)
			local commentButton = card.Reactions:FindFirstChild("CommentButton")
			if commentButton and openComments then
				commentButton.Activated:Connect(function()
					openComments(post, render)
				end)
			end
		end
		card.Visible = true
		card.Parent = list
		return card
	end

	local function updateOutfits(first: number, last: number, cardHeight: number)
		local center = (list.CanvasPosition.Y + list.AbsoluteWindowSize.Y / 2) / cardHeight + 0.5
		local indexes = {}
		for index = first, last do
			table.insert(indexes, index)
		end
		table.sort(indexes, function(a, b)
			return math.abs(a - center) < math.abs(b - center)
		end)
		local posts = {}
		for _, index in indexes do
			table.insert(posts, state.posts[index])
		end
		task.spawn(outfits.update, outfits, posts)
	end

	local function renderOutfit(card: any, post: any)
		local frame = card.Body.Outfit
		local model = outfits.models[post]
		frame.Skeleton.Visible = not model and not outfits.failed[post]
		frame.FailedLabel.Visible = outfits.failed[post] == true
		if model and not model:IsDescendantOf(card) then
			OutfitView.place(frame.Viewport, model)
		end
	end

	local function renderReactions(card: any, post: any)
		local errorCode = likes.errors[post]
		card.Reactions.LikeButton.Text = `{if post.liked then "♥" else "♡"} {math.max(0, post.likeCount)}`
		card.Reactions.NoticeLabel.Text = if errorCode then Errors.messageFor(errorCode) else ""
		card.Reactions.NoticeLabel.Visible = errorCode ~= nil
		local commentButton = card.Reactions:FindFirstChild("CommentButton")
		if commentButton then
			commentButton.Visible = openComments ~= nil
			commentButton.Text = `댓글 {math.max(0, post.commentCount)}`
		end
	end

	local function renderCards(width: number, cardHeight: number): number
		local first, last =
			FeedState.visibleRange(list.CanvasPosition.Y, list.AbsoluteWindowSize.Y, cardHeight, #state.posts)
		if canShowOutfits then
			updateOutfits(first, last, cardHeight)
		end
		local visible: { [any]: number } = {}
		for index = first, last do
			visible[state.posts[index]] = index
		end
		for post, card in cards do
			if not visible[post] then
				card:Destroy()
				cards[post] = nil
			end
		end
		for post, index in visible do
			local card = cards[post] or createCard(post)
			cards[post] = card
			card.Size = UDim2.fromOffset(width, cardHeight)
			card.Position = UDim2.fromOffset(0, (index - 1) * cardHeight)
			if canShowOutfits then
				renderOutfit(card, post)
			end
			if hasReactions then
				renderReactions(card, post)
			end
		end
		return last
	end

	local function createSkeleton(): any
		local card = list.Template:Clone()
		card.BackgroundTransparency = 1
		Skeleton.blank(card)
		Skeleton.pulse(card)
		card.Visible = true
		card.Parent = list
		return card
	end

	local function renderSkeletons(count: number, width: number, cardHeight: number)
		while #skeletons > count do
			table.remove(skeletons):Destroy()
		end
		while #skeletons < count do
			table.insert(skeletons, createSkeleton())
		end
		for index, card in skeletons do
			card.Size = UDim2.fromOffset(width, cardHeight)
			card.Position = UDim2.fromOffset(0, (index - 1) * cardHeight)
		end
	end

	function render()
		for name, tab in tabs do
			tab.Indicator.Visible = name == state.tab and not state.topicId
		end
		if newPostsButton then
			newPostsButton.Visible = state:hasNewPosts()
			newPostsButton.Position = UDim2.new(newPostsButton.Position.X, list.Position.Y + NEW_POSTS_MARGIN)
		end
		local width = list.AbsoluteWindowSize.X
		if width == 0 then
			return
		end
		local count = #state.posts
		local size = list.Template.Size
		local cardHeight = width * size.Y.Scale + size.Y.Offset
		local isEmpty = state.isLoaded and count == 0 and not state.nextCursor
		local isFirstLoading = state.loading and count == 0

		moreButton.Text = if state.loading
			then "불러오는 중..."
			elseif state.errorCode then Errors.messageFor(state.errorCode)
			elseif isEmpty then if state.topicId then EMPTY_TOPIC_MESSAGE else EMPTY_MESSAGES[state.tab]
			else "더 보기"
		moreButton.Visible = not isFirstLoading
			and (state.loading or state.errorCode ~= nil or state.nextCursor ~= nil or isEmpty)
		moreButton.Interactable = not state.loading and not isEmpty
		moreButton.Position = UDim2.fromOffset(0, count * cardHeight)
		list.CanvasSize = UDim2.fromOffset(0, count * cardHeight + moreButton.Size.Y.Offset)

		local skeletonCount = if isFirstLoading then Skeleton.count(list.AbsoluteWindowSize.Y, cardHeight) else 0
		renderSkeletons(skeletonCount, width, cardHeight)
		local last = renderCards(width, cardHeight)
		local canLoad = state.canLoadEndlessly and state.nextCursor and not state.loading and not state.errorCode
		if canLoad and last >= count then
			task.spawn(state.loadMore, state)
		end
	end

	state = FeedState.new({ invoke = invoke, changed = render })
	likes = LikeState.new({ invoke = invoke, changed = render })
	outfits = OutfitLoader.new({ create = OutfitView.create, changed = render })

	list.Template.Visible = false
	list:GetPropertyChangedSignal("CanvasPosition"):Connect(render)
	list:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(render)
	moreButton.Activated:Connect(function()
		state:loadMore()
	end)
	local function show(tab: string, topicId: number?)
		list.CanvasPosition = Vector2.zero
		state:select(tab, topicId)
	end
	for name, tab in tabs do
		tab.Activated:Connect(function()
			show(name)
		end)
	end
	if newPostsButton then
		newPostsButton.Activated:Connect(function()
			show("ALL")
		end)
		task.spawn(function()
			local newPosts = remotes:WaitForChild("NewPosts", REMOTE_TIMEOUT_SECONDS) :: RemoteEvent?
			if newPosts then
				newPosts.OnClientEvent:Connect(function(latestId: number)
					state:setLatest(latestId)
				end)
			end
		end)
	end
	task.spawn(state.select, state, "ALL")
	return {
		add = function(post: any)
			state:add(post)
		end,
		retry = function()
			if state.errorCode then
				state:loadMore()
			end
		end,
		showTopic = function(topicId: number)
			show("ALL", topicId)
		end,
		setHidden = function(userId: number, hidden: boolean)
			state:setHidden(userId, hidden)
		end,
	}
end

return Feed
