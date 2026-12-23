--!strict

local Errors = require(script.Parent.Errors)
local Handle = require(script.Parent.Handle)
local Screens = require(script.Parent.Screens)

local REMOTE_TIMEOUT_SECONDS = 5
local MAX_BIO_LENGTH = 80

local ProfileEdit = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

local function isValidBio(bio: string): boolean
	local length = utf8.len(bio)
	return length ~= nil and length <= MAX_BIO_LENGTH and not string.find(bio, "[\r\n]")
end

function ProfileEdit.start(app: ScreenGui, remotes: Folder, onSaved: () -> ()): ()
	local screen = app:FindFirstChild("ProfileEdit") :: any
	if not screen then
		return
	end
	local profile = app:FindFirstChild("Profile") :: any
	local saving = false

	local function setSaving(value: boolean)
		saving = value
		for _, button in { screen.CloseButton, screen.SaveHandleButton, screen.SaveBioButton } do
			button.Interactable = not saving
		end
		screen.HandleInput.TextEditable = not saving
		screen.BioInput.TextEditable = not saving
	end

	local function save(remoteName: string, value: string, messageFor: (code: string) -> string)
		screen.ErrorLabel.Text = ""
		setSaving(true)
		local response = invoke(remotes, remoteName, value)
		setSaving(false)
		if response.ok then
			if screen.Visible or profile.Visible then
				onSaved()
			end
		else
			screen.ErrorLabel.Text = messageFor(response.code)
		end
	end

	local function saveHandle()
		if saving then
			return
		end
		local handle = string.lower(screen.HandleInput.Text)
		screen.HandleInput.Text = handle
		if Handle.isValid(handle) then
			save("SetHandle", handle, Handle.messageFor)
		else
			screen.ErrorLabel.Text = Handle.messageFor("INVALID_HANDLE")
		end
	end

	local function saveBio()
		if saving then
			return
		end
		local bio = screen.BioInput.Text
		if isValidBio(bio) then
			save("SetBio", bio, Errors.messageFor)
		else
			screen.ErrorLabel.Text = Errors.messageFor("INVALID_BIO")
		end
	end

	screen.Visible = false
	screen.HandleInput.ClearTextOnFocus = false
	screen.BioInput.ClearTextOnFocus = false
	screen.BioInput.MultiLine = false
	profile.EditButton.Activated:Connect(function()
		if screen.Visible then
			return
		end
		if not saving then
			screen.HandleInput.Text = string.sub(profile.HandleLabel.Text, 2)
			screen.BioInput.Text = profile.BioLabel.Text
			screen.ErrorLabel.Text = ""
		end
		Screens.show(app, "ProfileEdit")
	end)
	screen.CloseButton.Activated:Connect(function()
		Screens.show(app, "Profile")
	end)
	screen.SaveHandleButton.Activated:Connect(saveHandle)
	screen.SaveBioButton.Activated:Connect(saveBio)
end

return ProfileEdit
