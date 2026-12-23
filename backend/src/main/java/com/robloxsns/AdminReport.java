package com.robloxsns;

record AdminReport(long id, long reporterId, String targetType, long targetId, String reason, String status,
		long createdAt, String targetText, boolean targetHidden, boolean targetDeleted) {
}
