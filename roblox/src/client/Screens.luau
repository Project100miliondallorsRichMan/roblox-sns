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
	local screens: { GuiObject } = {}
	for _, name in { "Onboarding", table.unpack(Screens.NAMES) } do
		local screen = app:FindFirstChild(name) :: GuiObject?
		if screen then
			table.insert(screens, screen)
		end
	end

	local function update()
		local covered = false
		for _, screen in screens do
			covered = covered or screen.Visible
		end
		content.Feed.Interactable = not covered
		content.TabBar.Interactable = not covered
	end

	for _, screen in screens do
		screen:GetPropertyChangedSignal("Visible"):Connect(update)
	end
	update()
end

return Screens
