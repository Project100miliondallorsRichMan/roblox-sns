package com.robloxsns;

import java.util.List;
import java.util.Map;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
class NotificationController {

	private final NotificationService notifications;

	NotificationController(NotificationService notifications) {
		this.notifications = notifications;
	}

	@GetMapping("/api/notifications")
	NotificationPage find(@RequestHeader("X-Roblox-User-Id") long userId, @RequestParam(required = false) Long cursor,
			@RequestParam(defaultValue = "20") int limit) {
		return notifications.find(userId, cursor, limit);
	}

	@PostMapping("/api/notifications/unread")
	Map<String, List<Long>> findUnread(@RequestBody NotificationUnreadRequest request) {
		return Map.of("userIds", notifications.findUnread(request.userIds()));
	}

	@PostMapping("/api/notifications/read")
	Map<String, Object> markRead(@RequestHeader("X-Roblox-User-Id") long userId,
			@RequestBody NotificationReadRequest request) {
		notifications.markRead(userId, request.lastId());
		return Map.of();
	}

}
