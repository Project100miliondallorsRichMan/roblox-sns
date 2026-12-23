--!strict

local Screens = {
	NAMES = { "Compose", "Profile", "ProfileEdit", "UserList", "Comments" },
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

	local function updateFeed()
		local covered = false
		for _, screen in screens do
			covered = covered or screen.Visible
		end
		content.Feed.Interactable = not covered
		content.TabBar.Interactable = not covered
	end

	for _, screen in screens do
		screen:GetPropertyChangedSignal("Visible"):Connect(updateFeed)
	end
	updateFeed()

	if onboarding then
		local function updateContent()
			content.Interactable = not onboarding.Visible
		end
		onboarding:GetPropertyChangedSignal("Visible"):Connect(updateContent)
		updateContent()
	end
end

return Screens
