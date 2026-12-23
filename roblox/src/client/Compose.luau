--!strict

local Errors = require(script.Parent.Errors)
local PostForm = require(script.Parent.PostForm)
local Screens = require(script.Parent.Screens)

local REMOTE_TIMEOUT_SECONDS = 5

local Compose = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

function Compose.start(app: ScreenGui, remotes: Folder): ()
	local compose = app:FindFirstChild("Compose") :: Frame?
	if not compose then
		return
	end
	local closeButton = compose:FindFirstChild("CloseButton") :: GuiButton
	local outfitTab = compose:FindFirstChild("OutfitTab") :: TextButton
	local textTab = compose:FindFirstChild("TextTab") :: TextButton
	local presets = compose:FindFirstChild("Presets") :: Frame
	local card = compose:FindFirstChild("Card") :: Frame
	local captionInput = compose:FindFirstChild("CaptionInput") :: TextBox
	local restrictedLabel = compose:FindFirstChild("RestrictedLabel") :: TextLabel
	local errorLabel = compose:FindFirstChild("ErrorLabel") :: TextLabel
	local submitButton = compose:FindFirstChild("SubmitButton") :: TextButton

	local defaultCardColor = card.BackgroundColor3
	local submitText = submitButton.Text
	local postType = "OUTFIT"
	local bgPreset: string? = nil
	local canShareContent: boolean? = nil
	local checking = false
	local saving = false
	local failedWhileHidden = false

	local function render()
		local restricted = canShareContent == false
		restrictedLabel.Visible = restricted
		for _, element in { outfitTab, textTab, card, captionInput, errorLabel, submitButton } :: { GuiObject } do
			element.Visible = not restricted
		end
		presets.Visible = not restricted and postType == "TEXT_CARD"

		for _, button in { closeButton, table.unpack(presets:GetChildren()) } :: { Instance } do
			if button:IsA("GuiButton") then
				button.Interactable = not saving
			end
		end
		outfitTab.Interactable = not saving and postType ~= "OUTFIT"
		textTab.Interactable = not saving and postType ~= "TEXT_CARD"
		captionInput.TextEditable = not saving
		submitButton.Interactable = canShareContent == true and not saving
		submitButton.Text = if saving then "저장 중..." else submitText
	end

	local function open()
		if compose.Visible then
			return
		end
		Screens.show(app, "Compose")
		if checking or saving then
			return
		end
		checking = true
		canShareContent = nil
		if not failedWhileHidden then
			errorLabel.Text = ""
		end
		failedWhileHidden = false
		render()
		local me = invoke(remotes, "GetMe")
		checking = false
		if me.ok then
			canShareContent = me.canShareContent
		else
			errorLabel.Text = Errors.messageFor(me.code)
		end
		render()
	end

	local function submit()
		if saving or not canShareContent then
			return
		end
		local payload, code = PostForm.build(postType, bgPreset, captionInput.Text, nil)
		if not payload then
			errorLabel.Text = Errors.messageFor(code :: string)
			return
		end
		saving = true
		errorLabel.Text = ""
		render()
		local response = invoke(remotes, "CreatePost", payload)
		saving = false
		if response.ok then
			captionInput.Text = ""
			bgPreset = nil
			card.BackgroundColor3 = defaultCardColor
			compose.Visible = false
		else
			errorLabel.Text = Errors.messageFor(response.code)
			failedWhileHidden = not compose.Visible
		end
		render()
	end

	local function selectTab(selectedType: string)
		postType = selectedType
		errorLabel.Text = ""
		render()
	end

	captionInput.ClearTextOnFocus = false
	compose.Visible = false
	for _, preset in presets:GetChildren() do
		if preset:IsA("GuiButton") then
			preset.Activated:Connect(function()
				bgPreset = preset.Name
				card.BackgroundColor3 = preset.BackgroundColor3
			end)
		end
	end
	for _, button in app:GetDescendants() do
		if button.Name == "ComposeButton" and button:IsA("GuiButton") then
			button.Activated:Connect(open)
		end
	end
	closeButton.Activated:Connect(function()
		compose.Visible = false
	end)
	outfitTab.Activated:Connect(function()
		selectTab("OUTFIT")
	end)
	textTab.Activated:Connect(function()
		selectTab("TEXT_CARD")
	end)
	submitButton.Activated:Connect(submit)
end

return Compose
