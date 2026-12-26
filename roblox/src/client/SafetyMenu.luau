--!strict

local Errors = require(script.Parent.Errors)

local REMOTE_TIMEOUT_SECONDS = 5
local BLOCK_SECONDS = 1

export type Target = { type: "POST" | "COMMENT" | "USER", id: number, userId: number, handle: string }

local SafetyMenu = {}

function SafetyMenu.start(
	app: ScreenGui,
	remotes: Folder,
	onBlockChanged: (userId: number, blocked: boolean) -> ()
): { open: (target: Target) -> (), unblock: (userId: number) -> any }?
	local menu = app:FindFirstChild("SafetyMenu") :: any
	if not menu then
		return nil
	end
	local panel = menu.Panel
	local blockedUserIds: { [number]: boolean } = {}
	local target: Target
	local openCount = 0
	local confirming = false
	local blockedUntil = 0

	local function invoke(name: string, ...: any): any
		local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
		if not remote then
			return { ok = false, code = "SERVER_ERROR" }
		end
		local succeeded, response = pcall(remote.InvokeServer, remote, ...)
		return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
	end

	local function setSending(sending: boolean)
		panel.ReportButton.Interactable = not sending
		panel.BlockButton.Interactable = not sending
		for _, button in panel.Reasons:GetChildren() do
			if button:IsA("GuiButton") then
				button.Interactable = not sending
			end
		end
	end

	local function renderBlockButton()
		panel.BlockButton.Text = if blockedUserIds[target.userId]
			then "차단 해제"
			elseif confirming then "정말 차단할까요?"
			else "차단하기"
	end

	local function showNotice(text: string)
		panel.NoticeLabel.Text = text
		panel.NoticeLabel.Visible = true
	end

	local function setBlocked(userId: number, blocked: boolean): any
		local response = invoke("BlockUser", userId, blocked)
		if response.ok then
			blockedUserIds[userId] = blocked
			onBlockChanged(userId, blocked)
		end
		return response
	end

	local function toggleBlock()
		local userId = target.userId
		local blocked = not blockedUserIds[userId]
		if blocked and not confirming then
			confirming = true
			renderBlockButton()
			return
		end
		local requestedOpen = openCount
		confirming = false
		panel.NoticeLabel.Visible = false
		setSending(true)
		local response = setBlocked(userId, blocked)
		renderBlockButton()
		if requestedOpen ~= openCount then
			return
		end
		setSending(false)
		if response.ok then
			showNotice(if blocked then "차단했어요." else "차단을 해제했어요.")
		else
			showNotice(Errors.messageFor(response.code))
		end
	end

	local function report(reason: string)
		local requestedOpen = openCount
		panel.NoticeLabel.Visible = false
		setSending(true)
		local response = invoke("Report", { targetType = target.type, targetId = target.id, reason = reason })
		if requestedOpen ~= openCount then
			return
		end
		setSending(false)
		if response.ok then
			panel.Reasons.Visible = false
		end
		showNotice(if response.ok then "신고했어요." else Errors.messageFor(response.code))
	end

	local function setReasonsVisible(visible: boolean)
		panel.Reasons.Visible = visible
		panel.ReportButton.Visible = not visible
		panel.BlockButton.Visible = not visible
		panel.NoticeLabel.Visible = false
	end

	local function close()
		menu.Visible = false
	end

	menu.Visible = false
	menu.Activated:Connect(close)
	panel.CloseButton.Activated:Connect(close)
	panel.BlockButton.Activated:Connect(toggleBlock)
	panel.ReportButton.Activated:Connect(function()
		setReasonsVisible(true)
		blockedUntil = os.clock() + BLOCK_SECONDS
	end)
	for _, button in panel.Reasons:GetChildren() do
		if button:IsA("GuiButton") then
			button.Activated:Connect(function()
				if os.clock() < blockedUntil then
					blockedUntil = os.clock() + BLOCK_SECONDS
					return
				end
				report(button.Name)
			end)
		end
	end
	return {
		open = function(newTarget: Target)
			openCount += 1
			target = newTarget
			confirming = false
			panel.TitleLabel.Text = `@{target.handle}`
			setReasonsVisible(false)
			setSending(false)
			renderBlockButton()
			menu.Visible = true
		end,
		unblock = function(userId: number): any
			return setBlocked(userId, false)
		end,
	}
end

return SafetyMenu
