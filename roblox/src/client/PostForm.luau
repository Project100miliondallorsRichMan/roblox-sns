--!strict

local MAX_CAPTION_LENGTH = 150

local PostForm = {}

function PostForm.build(
	postType: string,
	bgPreset: string?,
	caption: string,
	topicId: number?
): ({ [string]: any }?, string?)
	local isTextCard = postType == "TEXT_CARD"
	local hasText = string.find(caption, "%S") ~= nil
	local length = utf8.len(caption)
	if hasText and (not length or length > MAX_CAPTION_LENGTH) or isTextCard and not hasText then
		return nil, "INVALID_TEXT"
	end
	if isTextCard and not bgPreset then
		return nil, "PRESET_REQUIRED"
	end
	return {
		type = postType,
		bgPreset = if isTextCard then bgPreset else nil,
		caption = if hasText then caption else nil,
		topicId = topicId,
	}, nil
end

return PostForm
