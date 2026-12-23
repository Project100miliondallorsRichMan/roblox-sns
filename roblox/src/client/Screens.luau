--!strict

local NAMES = { "Compose", "Profile", "ProfileEdit", "UserList" }

local Screens = {}

function Screens.show(app: Instance, name: string): ()
	for _, screenName in NAMES do
		local screen = app:FindFirstChild(screenName) :: GuiObject?
		if screen then
			screen.Visible = screenName == name
		end
	end
end

return Screens
