package com.robloxsns;

import tools.jackson.databind.JsonNode;

record Post(long id, long authorId, String authorHandle, String type, JsonNode outfit, String bgPreset, String caption,
		Long topicId, int likeCount, int commentCount, long createdAt) {
}
