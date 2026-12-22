package com.robloxsns;

import java.util.Map;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

@RestController
class UserController {

	private final UserRepository users;

	private final HandleService handles;

	UserController(UserRepository users, HandleService handles) {
		this.users = users;
		this.handles = handles;
	}

	@PostMapping("/api/users/sync")
	SyncResponse sync(@RequestHeader("X-Roblox-User-Id") long userId, @RequestBody SyncRequest request) {
		String handle = users.upsert(userId, request.username());
		return new SyncResponse(handle, users.findHiddenUserIds(userId));
	}

	@PatchMapping("/api/users/me/profile")
	ProfileResponse updateProfile(@RequestHeader("X-Roblox-User-Id") long userId, @RequestBody ProfileRequest request) {
		handles.changeHandle(userId, request.handle());
		return new ProfileResponse(request.handle());
	}

	@ExceptionHandler
	ResponseEntity<Map<String, String>> handleError(HandleException e) {
		return ResponseEntity.status(e.status).body(Map.of("code", e.code));
	}

}
