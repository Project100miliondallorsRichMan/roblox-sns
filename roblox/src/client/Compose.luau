--!strict

local Errors = require(script.Parent.Errors)
local PostForm = require(script.Parent.PostForm)
local Screens = require(script.Parent.Screens)

local REMOTE_TIMEOUT_SECONDS = 5

type Topic = { id: number, title: string }

local Compose = {}

local function invoke(remotes: Folder, name: string, ...: any): any
	local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false, code = "SERVER_ERROR" }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

function Compose.start(app: ScreenGui, remotes: Folder, onPosted: ((post: any) -> ())?): { open: (topic: Topic?) -> () }?
	local compose = app:FindFirstChild("Compose") :: Frame?
	if not compose then
		return nil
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
	local topicButton = compose:FindFirstChild("TopicButton") :: TextButton?

	local defaultCardColor = card.BackgroundColor3
	local submitText = submitButton.Text
	local postType = "OUTFIT"
	local bgPreset: string? = nil
	local canShareContent: boolean? = nil
	local checking = false
	local saving = false
	local failedWhileHidden = false
	local topic: Topic? = nil
	local joined = false
	local topicRequest: {}? = nil
	local loadingTopic = false
	local unlockedPresets: { [string]: boolean } = {}
	local loadingDecorations = false

	local function isLocked(preset: Instance): boolean
		return preset:FindFirstChild("Lock") ~= nil and not unlockedPresets[preset.Name]
	end

	local function render()
		local restricted = canShareContent == false
		restrictedLabel.Visible = restricted
		for _, element in { outfitTab, textTab, card, captionInput, errorLabel, submitButton } :: { GuiObject } do
			element.Visible = not restricted
		end
		presets.Visible = not restricted and postType == "TEXT_CARD"

		closeButton.Interactable = not saving
		for _, preset in presets:GetChildren() do
			if preset:IsA("GuiButton") then
				local locked = isLocked(preset)
				preset.Interactable = not saving and not locked
				local lock = preset:FindFirstChild("Lock") :: GuiObject?
				if lock then
					lock.Visible = locked
				end
			end
		end
		outfitTab.Interactable = not saving and postType ~= "OUTFIT"
		textTab.Interactable = not saving and postType ~= "TEXT_CARD"
		for tabType, tab in { OUTFIT = outfitTab, TEXT_CARD = textTab } do
			local indicator = tab:FindFirstChild("Indicator") :: GuiObject?
			if indicator then
				indicator.Visible = tabType == postType
			end
		end
		captionInput.TextEditable = not saving
		submitButton.Interactable = canShareContent == true and not saving
		submitButton.Text = if saving then "저장 중..." else submitText
		if topicButton then
			topicButton.Visible = not restricted and topic ~= nil
			topicButton.Interactable = not saving
			topicButton.Text = if topic then `{if joined then "참여 중" else "참여하기"} · 오늘의 주제: {topic.title}` else ""
		end
	end

	local function loadTopic()
		if loadingTopic then
			return
		end
		loadingTopic = true
		while topicRequest do
			local request = topicRequest
			local response = invoke(remotes, "GetTopic")
			if request == topicRequest then
				topicRequest = nil
				topic = if response.ok then response.topic else nil
				render()
			end
		end
		loadingTopic = false
	end

	local function loadDecorations()
		if loadingDecorations then
			return
		end
		loadingDecorations = true
		local response = invoke(remotes, "GetDecorations")
		loadingDecorations = false
		unlockedPresets = {}
		if response.ok then
			for _, decoration in response.decorations do
				if decoration.type == "BACKGROUND" then
					unlockedPresets[decoration.name] = response.points >= decoration.requiredPoints
				end
			end
		end
		local selected = bgPreset and presets:FindFirstChild(bgPreset)
		if selected and isLocked(selected) then
			bgPreset = nil
			card.BackgroundColor3 = defaultCardColor
		end
		render()
	end

	local function open(selectedTopic: Topic?)
		local wasVisible = compose.Visible
		if wasVisible and not selectedTopic then
			return
		end
		Screens.show(app, "Compose")
		if not wasVisible then
			task.spawn(loadDecorations)
		end
		if saving then
			return
		end
		if selectedTopic or not (failedWhileHidden and joined) then
			topic = selectedTopic
			joined = selectedTopic ~= nil
			topicRequest = if selectedTopic or not topicButton then nil else {}
			task.spawn(loadTopic)
		end
		if wasVisible or checking then
			render()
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
		local payload, code = PostForm.build(postType, bgPreset, captionInput.Text, if joined and topic then topic.id else nil)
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
			topic = nil
			joined = false
			bgPreset = nil
			card.BackgroundColor3 = defaultCardColor
			compose.Visible = false
			if onPosted then
				onPosted(response.post)
			end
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
			button.Activated:Connect(function()
				open()
			end)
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
	if topicButton then
		topicButton.Activated:Connect(function()
			if saving or not topic then
				return
			end
			joined = not joined
			render()
		end)
	end
	return { open = open }
end

return Compose
