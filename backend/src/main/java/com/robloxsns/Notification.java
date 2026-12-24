package com.robloxsns;

record Notification(long id, String type, long actorId, String actorHandle, Long postId, String postCaption,
		boolean read, long createdAt) {
}
