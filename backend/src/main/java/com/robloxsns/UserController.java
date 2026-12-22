package com.robloxsns;

import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

@RestController
class UserController {

	private final UserRepository users;

	UserController(UserRepository users) {
		this.users = users;
	}

	@PostMapping("/api/users/sync")
	SyncResponse sync(@RequestHeader("X-Roblox-User-Id") long userId, @RequestBody SyncRequest request) {
		String handle = users.upsert(userId, request.username());
		return new SyncResponse(handle, users.findHiddenUserIds(userId));
	}

}
