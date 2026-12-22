package com.robloxsns;

import tools.jackson.databind.JsonNode;

record PostRequest(String type, JsonNode outfit, String bgPreset, String caption, Long topicId) {
}
