package com.robloxsns;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

@Service
class NotificationService {

	private static final int MAX_USERS = 100;

	private final NotificationRepository notifications;

	private final BlockRepository blocks;

	NotificationService(NotificationRepository notifications, BlockRepository blocks) {
		this.notifications = notifications;
		this.blocks = blocks;
	}

	NotificationPage find(long userId, Long cursor, int limit) {
		require(limit >= 1 && limit <= 50 && (cursor == null || cursor > 0), HttpStatus.BAD_REQUEST,
				"INVALID_REQUEST");
		require(blocks.userExists(userId), HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
		List<Notification> found = notifications.find(userId, cursor == null ? Long.MAX_VALUE : cursor, limit + 1);
		if (found.size() <= limit) {
			return new NotificationPage(found, null);
		}
		return new NotificationPage(found.subList(0, limit), found.get(limit - 1).id());
	}

	List<Long> findUnread(List<Long> userIds) {
		require(userIds != null && !userIds.isEmpty() && userIds.size() <= MAX_USERS && !userIds.contains(null),
				HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		return notifications.findUnread(userIds);
	}

	void markRead(long userId, Long lastId) {
		require(lastId != null && lastId > 0, HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		require(blocks.userExists(userId), HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
		notifications.markRead(userId, lastId);
	}

	private void require(boolean satisfied, HttpStatus status, String code) {
		if (!satisfied) {
			throw new ApiException(status, code);
		}
	}

}
