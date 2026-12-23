package com.robloxsns;

import java.util.Map;

import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

@RestController
class FollowController {

	private final FollowService follows;

	FollowController(FollowService follows) {
		this.follows = follows;
	}

	@PutMapping("/api/users/{id}/follow")
	Map<String, Object> follow(@RequestHeader("X-Roblox-User-Id") long userId, @PathVariable long id) {
		follows.follow(userId, id);
		return Map.of();
	}

	@DeleteMapping("/api/users/{id}/follow")
	Map<String, Object> unfollow(@RequestHeader("X-Roblox-User-Id") long userId, @PathVariable long id) {
		follows.unfollow(userId, id);
		return Map.of();
	}

}
