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

return Screens
