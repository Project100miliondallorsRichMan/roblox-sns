--!strict

local REMOTE_TIMEOUT_SECONDS = 5

type Topic = { id: number, title: string }

local Topic = {}

local function getTopic(remotes: Folder): any
	local remote = remotes:WaitForChild("GetTopic", REMOTE_TIMEOUT_SECONDS) :: RemoteFunction?
	if not remote then
		return { ok = false }
	end
	local succeeded, response = pcall(remote.InvokeServer, remote)
	return if succeeded then response else { ok = false }
end

function Topic.start(
	app: ScreenGui,
	remotes: Folder,
	join: ((topic: Topic?) -> ())?,
	showPosts: ((topicId: number) -> ())?
): (() -> ())?
	local content = app:FindFirstChild("Content") :: any
	local rightPanel = content.RightPanel
	local banner = content.Feed:FindFirstChild("Topic")
	local panel = rightPanel:FindFirstChild("Topic")
	if not banner or not panel or not showPosts then
		return nil
	end
	local list = content.Feed.List
	local listPosition, listSize = list.Position, list.Size
	local topic: Topic? = nil
	local failed = false
	local loading = false

	local function render()
		local hasContent = topic ~= nil or failed
		for _, frame in { banner, panel } do
			frame.TitleButton.Text = if topic
				then topic.title
				elseif loading then "불러오는 중..."
				else "오늘의 주제를 불러오지 못했어요. 눌러서 다시 시도해 주세요."
			frame.JoinButton.Visible = topic ~= nil and join ~= nil
		end
		panel.Visible = hasContent
		banner.Visible = hasContent and not rightPanel.Visible
		local bannerHeight = UDim2.fromOffset(0, if banner.Visible then banner.Size.Y.Offset else 0)
		list.Position = listPosition + bannerHeight
		list.Size = listSize - bannerHeight
	end

	local function load()
		if loading then
			return
		end
		loading = true
		render()
		local response = getTopic(remotes)
		loading = false
		failed = not response.ok
		topic = response.topic
		render()
	end

	for _, frame in { banner, panel } do
		frame.TitleButton.Activated:Connect(function()
			if topic then
				showPosts(topic.id)
			else
				load()
			end
		end)
		frame.JoinButton.Activated:Connect(function()
			if topic and join then
				join(topic)
			end
		end)
	end
	rightPanel:GetPropertyChangedSignal("Visible"):Connect(render)
	task.spawn(load)
	return function()
		if failed then
			load()
		end
	end
end

return Topic
