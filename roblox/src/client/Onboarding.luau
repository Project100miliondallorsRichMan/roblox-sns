--!strict

local Handle = require(script.Parent.Handle)

local RETRY_DELAY_SECONDS = 10
local SAVE_DELAY_SECONDS = 2

type Response = { ok: true, handle: string? } | { ok: false, code: string }

local Onboarding = {}

local function invoke(remote: RemoteFunction, ...: any): Response
	local succeeded, response = pcall(remote.InvokeServer, remote, ...)
	return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
end

function Onboarding.start(app: ScreenGui, remotes: Folder): ()
	local onboarding = app:FindFirstChild("Onboarding") :: Frame
	local loading = onboarding:FindFirstChild("Loading") :: TextLabel
	local failed = onboarding:FindFirstChild("Failed") :: Frame
	local retryButton = failed:FindFirstChild("RetryButton") :: TextButton
	local form = onboarding:FindFirstChild("Form") :: Frame
	local handleInput = form:FindFirstChild("HandleInput") :: TextBox
	local errorLabel = form:FindFirstChild("ErrorLabel") :: TextLabel
	local saveButton = form:FindFirstChild("SaveButton") :: TextButton

	local function showOnly(target: GuiObject)
		loading.Visible = target == loading
		failed.Visible = target == failed
		form.Visible = target == form
	end

	showOnly(loading)
	local getMe = remotes:WaitForChild("GetMe") :: RemoteFunction
	local setHandle = remotes:WaitForChild("SetHandle") :: RemoteFunction

	local function waitForRetry()
		retryButton.Interactable = false
		showOnly(failed)
		for remaining = RETRY_DELAY_SECONDS, 1, -1 do
			retryButton.Text = `다시 시도 ({remaining}초)`
			task.wait(1)
		end
		retryButton.Text = "다시 시도"
		retryButton.Interactable = true
		retryButton.Activated:Wait()
	end

	local function loadHandle(): string?
		while true do
			showOnly(loading)
			local me = invoke(getMe)
			if me.ok then
				return me.handle
			end
			waitForRetry()
		end
	end

	local function save()
		local handle = string.lower(handleInput.Text)
		handleInput.Text = handle
		if not Handle.isValid(handle) then
			errorLabel.Text = Handle.messageFor("INVALID_HANDLE")
			return
		end

		errorLabel.Text = ""
		saveButton.Interactable = false
		saveButton.Text = "저장 중..."
		handleInput.TextEditable = false

		local response = invoke(setHandle, handle)
		if response.ok then
			onboarding.Visible = false
			return
		end

		errorLabel.Text = Handle.messageFor(response.code)
		handleInput.TextEditable = true
		task.wait(SAVE_DELAY_SECONDS)
		saveButton.Text = "저장"
		saveButton.Interactable = true
	end

	if loadHandle() then
		onboarding.Visible = false
		return
	end

	errorLabel.Text = ""
	saveButton.Activated:Connect(save)
	showOnly(form)
end

return Onboarding
