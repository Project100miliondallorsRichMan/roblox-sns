--!strict

local CONFIRM_SECONDS = 3
local BLOCK_SECONDS = 1

local DeleteButton = {}

local blockedUntil = 0

function DeleteButton.connect(button: any, delete: () -> boolean)
	local confirmation: any = nil
	button.Activated:Connect(function()
		if os.clock() < blockedUntil then
			blockedUntil = os.clock() + BLOCK_SECONDS
			return
		end
		if not confirmation then
			local current = {}
			confirmation = current
			button.Text = "정말 삭제할까요?"
			task.delay(CONFIRM_SECONDS, function()
				if confirmation == current then
					confirmation = nil
					button.Text = "삭제"
				end
			end)
			return
		end
		confirmation = nil
		button.Interactable = false
		button.Text = "삭제 중..."
		if delete() then
			blockedUntil = os.clock() + BLOCK_SECONDS
		else
			button.Interactable = true
			button.Text = "삭제하지 못했어요"
		end
	end)
end

return DeleteButton
