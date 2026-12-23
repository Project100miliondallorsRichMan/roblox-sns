--!strict

local Players = game:GetService("Players")

local CommentState = require(script.Parent.CommentState)
local Errors = require(script.Parent.Errors)
local Screens = require(script.Parent.Screens)

local REMOTE_TIMEOUT_SECONDS = 5

local Comments = {}

function Comments.start(
	app: ScreenGui,
	remotes: Folder,
	openProfile: ((handle: string) -> ())?,
	openMenu: ((target: any) -> ())?
): { open: (post: any, changed: () -> ()) -> (), setHidden: (userId: number, hidden: boolean) -> () }?
	local screen = app:FindFirstChild("Comments") :: any
	if not screen then
		return nil
	end
	local list = screen.List
	local items: { [any]: any } = {}
	local state: any
	local onCountChanged: () -> ()

	local function createItem(comment: any): any
		local item = list.Template:Clone()
		item.Avatar.Image = `rbxthumb://type=AvatarHeadShot&id={comment.authorId}&w=150&h=150`
		item.HandleButton.Text = `@{comment.authorHandle}`
		item.HandleButton.Activated:Connect(function()
			if openProfile then
				openProfile(comment.authorHandle)
			end
		end)
		item.ContentLabel.Text = comment.content
		item.DeleteButton.Visible = state:canDelete(comment)
		local confirming = false
		item.DeleteButton.Activated:Connect(function()
			if not confirming then
				confirming = true
				item.DeleteButton.Text = "정말 삭제할까요?"
				return
			end
			item.DeleteButton.Interactable = false
			item.DeleteButton.Text = "삭제 중..."
			if not state:delete(comment.id) then
				confirming = false
				item.DeleteButton.Interactable = true
				item.DeleteButton.Text = "삭제하지 못했어요"
			end
		end)
		local menuButton = item:FindFirstChild("MenuButton")
		if menuButton then
			menuButton.Visible = openMenu ~= nil and comment.authorId ~= Players.LocalPlayer.UserId
			menuButton.Activated:Connect(function()
				if openMenu then
					openMenu({
						type = "COMMENT",
						id = comment.id,
						userId = comment.authorId,
						handle = comment.authorHandle,
					})
				end
			end)
		end
		item.Visible = true
		item.Parent = list
		return item
	end

	local function render()
		for index, comment in state.comments do
			local item = items[comment] or createItem(comment)
			items[comment] = item
			item.LayoutOrder = index
		end
		for comment, item in items do
			if not table.find(state.comments, comment) then
				item:Destroy()
				items[comment] = nil
			end
		end
		list.MoreButton.LayoutOrder = #state.comments + 1
		list.MoreButton.Text = if state.loading
			then "불러오는 중..."
			elseif state.loadError then Errors.messageFor(state.loadError)
			elseif state.nextCursor then "더 보기"
			else "아직 댓글이 없어요"
		list.MoreButton.Visible = state.loading or state.loadError ~= nil or state.nextCursor ~= nil or #state.comments == 0
		list.MoreButton.Interactable = not state.loading and (state.loadError ~= nil or state.nextCursor ~= nil)
		screen.Input.TextEditable = not state.saving
		screen.SubmitButton.Interactable = not state.saving
		screen.ErrorLabel.Text = if state.submitError then Errors.messageFor(state.submitError) else ""
		onCountChanged()
	end

	state = CommentState.new({
		invoke = function(name: string, ...: any): any
			local remote = remotes:WaitForChild(name, REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
			if not remote then
				return { ok = false, code = "SERVER_ERROR" }
			end
			local succeeded, response = pcall(remote.InvokeServer, remote, ...)
			return if succeeded then response else { ok = false, code = "SERVER_ERROR" }
		end,
		changed = render,
		userId = Players.LocalPlayer.UserId,
	})

	screen.Visible = false
	list.Template.Visible = false
	screen.Input.ClearTextOnFocus = false
	screen.CloseButton.Activated:Connect(function()
		screen.Visible = false
	end)
	list.MoreButton.Activated:Connect(function()
		state:loadMore()
	end)
	screen.SubmitButton.Activated:Connect(function()
		local postId = state.post.id
		if state:submit(screen.Input.Text) and state.post.id == postId then
			screen.Input.Text = ""
		end
	end)
	return {
		open = function(post: any, changed: () -> ())
			if not state.post or state.post.id ~= post.id then
				screen.Input.Text = ""
			end
			onCountChanged = changed
			list.CanvasPosition = Vector2.zero
			Screens.show(app, "Comments")
			state:open(post)
		end,
		setHidden = function(userId: number, hidden: boolean)
			state:setHidden(userId, hidden)
			if hidden and state.post and state.post.authorId == userId then
				screen.Visible = false
			end
		end,
	}
end

return Comments
