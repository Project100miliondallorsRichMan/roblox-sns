--!strict

local REOPEN_DELAY_SECONDS = 0.5

local Screens = {
	NAMES = { "Compose", "Profile", "ProfileEdit", "UserList", "Comments", "Notifications" },
}

function Screens.show(app: Instance, name: string): ()
	for _, screenName in Screens.NAMES do
		local screen = app:FindFirstChild(screenName) :: GuiObject?
		if screen then
			screen.Visible = screenName == name
		end
	end
end

function Screens.guard(app: Instance): ()
	local content = app:FindFirstChild("Content") :: any
	local onboarding = app:FindFirstChild("Onboarding") :: GuiObject?
	local screens: { GuiObject } = {}
	for _, name in Screens.NAMES do
		local screen = app:FindFirstChild(name) :: GuiObject?
		if screen then
			table.insert(screens, screen)
		end
	end

	local function isCovered(): boolean
		for _, screen in screens do
			if screen.Visible then
				return true
			end
		end
		return false
	end

	local function setFeedInteractable(interactable: boolean)
		content.Feed.Interactable = interactable
		content.TabBar.Interactable = interactable
	end

	local changeCount = 0
	local function updateFeed()
		changeCount += 1
		if isCovered() then
			setFeedInteractable(false)
			return
		end
		local closedAt = changeCount
		task.delay(REOPEN_DELAY_SECONDS, function()
			if changeCount == closedAt then
				setFeedInteractable(true)
			end
		end)
	end

	for _, screen in screens do
		screen:GetPropertyChangedSignal("Visible"):Connect(updateFeed)
	end
	setFeedInteractable(not isCovered())

	if onboarding then
		local function updateContent()
			content.Interactable = not onboarding.Visible
		end
		onboarding:GetPropertyChangedSignal("Visible"):Connect(updateContent)
		updateContent()
	end
end

return Screens
