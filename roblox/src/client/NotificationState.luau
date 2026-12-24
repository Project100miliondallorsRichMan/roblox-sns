--!strict

local MESSAGES: { [string]: string } = {
	LIKE = "글을 좋아해요",
	COMMENT = "글에 댓글을 남겼어요",
	FOLLOW = "팔로우해요",
}

type Deps = { invoke: (name: string, ...any) -> any, changed: () -> () }

local NotificationState = {}
NotificationState.__index = NotificationState

function NotificationState.new(deps: Deps)
	return setmetatable({
		deps = deps,
		notifications = {} :: { any },
		nextCursor = nil :: number?,
		loading = false,
		errorCode = nil :: string?,
	}, NotificationState)
end

local function hasUnread(notifications: { any }): boolean
	for _, notification in notifications do
		if not notification.read then
			return true
		end
	end
	return false
end

local function load(self: any)
	local cursor = self.nextCursor
	self.loading = true
	self.errorCode = nil
	self.deps.changed()
	local response = self.deps.invoke("GetNotifications", cursor)
	self.loading = false
	if response.ok then
		for _, notification in response.notifications do
			table.insert(self.notifications, notification)
		end
		self.nextCursor = response.nextCursor
	else
		self.errorCode = response.code
	end
	self.deps.changed()
	if response.ok and not cursor and hasUnread(response.notifications) then
		self.deps.invoke("ReadNotifications", response.notifications[1].id)
	end
end

function NotificationState.open(self: any)
	if self.loading then
		return
	end
	self.notifications = {}
	self.nextCursor = nil
	load(self)
end

function NotificationState.loadMore(self: any)
	if not self.loading and (self.errorCode or self.nextCursor) then
		load(self)
	end
end

function NotificationState.textFor(notification: any): string
	return `@{notification.actorHandle}님이 {MESSAGES[notification.type]}`
end

return NotificationState
