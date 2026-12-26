package com.robloxsns;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
class UserController {

	private final UserRepository users;

	private final ProfileService profiles;

	UserController(UserRepository users, ProfileService profiles) {
		this.users = users;
		this.profiles = profiles;
	}

	@PostMapping("/api/users/sync")
	SyncResponse sync(@RequestHeader("X-Roblox-User-Id") long userId, @RequestBody SyncRequest request) {
		if (request.username() == null || request.username().isBlank() || request.username().indexOf('\0') >= 0) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		String handle = users.upsert(userId, request.username());
		return new SyncResponse(handle, users.findHiddenUserIds(userId));
	}

	@GetMapping("/api/users/{handle}")
	ProfileView findProfile(@RequestHeader("X-Roblox-User-Id") long viewerId, @PathVariable String handle,
			@RequestParam(required = false) Long cursor, @RequestParam(defaultValue = "12") int limit) {
		return profiles.findProfile(viewerId, handle, cursor, limit);
	}

	@PatchMapping("/api/users/me/profile")
	ProfileResponse updateProfile(@RequestHeader("X-Roblox-User-Id") long userId, @RequestBody ProfileRequest request) {
		if (request.border() != null) {
			if (request.handle() != null || request.bio() != null) {
				throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
			}
			return profiles.changeBorder(userId, request.border());
		}
		if (request.bio() == null) {
			return profiles.changeHandle(userId, request.handle());
		}
		if (request.handle() != null) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		return profiles.changeBio(userId, request.bio());
	}

}
