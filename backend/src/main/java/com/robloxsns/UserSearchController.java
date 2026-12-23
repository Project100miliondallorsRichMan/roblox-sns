package com.robloxsns;

import java.util.List;
import java.util.Map;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
class UserSearchController {

	private static final String FIRST_PAGE = "" + Long.MAX_VALUE;

	private final UserSearchService search;

	UserSearchController(UserSearchService search) {
		this.search = search;
	}

	@GetMapping("/api/users")
	Map<String, List<UserSearchItem>> search(@RequestHeader("X-Roblox-User-Id") long viewerId,
			@RequestParam(defaultValue = "") String query, @RequestParam(defaultValue = "20") int limit) {
		return Map.of("users", search.search(viewerId, query, limit));
	}

	@GetMapping("/api/users/{id}/followers")
	UserSearchPage followers(@RequestHeader("X-Roblox-User-Id") long viewerId, @PathVariable long id,
			@RequestParam(defaultValue = FIRST_PAGE) long cursor, @RequestParam(defaultValue = "20") int limit) {
		return search.findFollowers(viewerId, id, cursor, limit);
	}

	@GetMapping("/api/users/{id}/following")
	UserSearchPage following(@RequestHeader("X-Roblox-User-Id") long viewerId, @PathVariable long id,
			@RequestParam(defaultValue = FIRST_PAGE) long cursor, @RequestParam(defaultValue = "20") int limit) {
		return search.findFollowing(viewerId, id, cursor, limit);
	}

}
