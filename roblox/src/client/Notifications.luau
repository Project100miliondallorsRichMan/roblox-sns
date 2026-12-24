--!strict

local Errors = require(script.Parent.Errors)
local NotificationState = require(script.Parent.NotificationState)
local Screens = require(script.Parent.Screens)

local REMOTE_TIMEOUT_SECONDS = 5

local Notifications = {}

function Notifications.start(app: ScreenGui, remotes: Folder, openProfile: ((handle: string) -> ())?): ()
	local screen = app:FindFirstChild("Notifications") :: any
	if not screen then
		return
	end
	local list = screen.List
	local items: { [any]: any } = {}
	local state: any

	local function createItem(notification: any): any
		local item = list.Template:Clone()
		item.Avatar.Image = `rbxthumb://type=AvatarHeadShot&id={notification.actorId}&w=150&h=150`
		item.MessageLabel.Text = NotificationState.textFor(notification)
		item.CaptionLabel.Text = notification.postCaption or ""
		item.UnreadBackground.Visible = not notification.read
		item.Activated:Connect(function()
			if openProfile then
				openProfile(notification.actorHandle)
			end
		end)
		item.Visible = true
		item.Parent = list
		return item
	end

	local function render()
		for index, notification in state.notifications do
			local item = items[notification] or createItem(notification)
			items[notification] = item
			item.LayoutOrder = index
		end
		for notification, item in items do
			if not table.find(state.notifications, notification) then
				item:Destroy()
				items[notification] = nil
			end
		end
		local canLoad = state.errorCode ~= nil or state.nextCursor ~= nil
		list.MoreButton.LayoutOrder = #state.notifications + 1
		list.MoreButton.Text = if state.loading
			then "불러오는 중..."
			elseif state.errorCode then Errors.messageFor(state.errorCode)
			elseif state.nextCursor then "더 보기"
			else "아직 알림이 없어요"
		list.MoreButton.Visible = state.loading or canLoad or #state.notifications == 0
		list.MoreButton.Interactable = not state.loading and canLoad
	end

	state = NotificationState.new({
		invoke = function(name: string, ...: any): any
			local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
			if not remote then
				return { ok = false, code = "SERVER_ERROR" }
			end
			local succeeded, response = pcall(remote.InvokeServer, remote, ...)
			return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
		end,
		changed = render,
	})

	local function showUnread(hasUnread: boolean)
		for _, instance in app:GetDescendants() do
			if instance.Name == "UnreadDot" and instance:IsA("Frame") then
				instance.Visible = hasUnread
			end
		end
	end

	screen.Visible = false
	list.Template.Visible = false
	for _, button in app:GetDescendants() do
		if button.Name == "NotificationButton" and button:IsA("GuiButton") then
			button.Activated:Connect(function()
				showUnread(false)
				list.CanvasPosition = Vector2.zero
				Screens.show(app, "Notifications")
				state:open()
			end)
		end
	end
	screen.CloseButton.Activated:Connect(function()
		screen.Visible = false
	end)
	list.MoreButton.Activated:Connect(function()
		state:loadMore()
	end)
	task.spawn(function()
		local unread = remotes:WaitForChild("UnreadNotifications", REMOTE_TIMEOUT_SECONDS) :: RemoteEvent?
		if unread then
			unread.OnClientEvent:Connect(showUnread)
		end
	end)
end

return Notifications
