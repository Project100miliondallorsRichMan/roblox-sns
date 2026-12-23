package com.robloxsns;

import java.util.Collections;
import java.util.Map;

import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
class PostController {

	private final PostService posts;

	PostController(PostService posts) {
		this.posts = posts;
	}

	@PostMapping("/api/posts")
	Post create(@RequestHeader("X-Roblox-User-Id") long userId, @RequestBody PostRequest request) {
		return posts.create(userId, request);
	}

	@GetMapping(value = "/api/posts", params = "tab=ALL")
	PostPage findFeed(@RequestParam(required = false) Long topicId, @RequestParam(required = false) Long cursor,
			@RequestParam(defaultValue = "10") int limit) {
		return posts.findFeed(topicId, cursor, limit);
	}

	@GetMapping(value = "/api/posts", params = "tab=FOLLOWING")
	PostPage findFollowingFeed(@RequestHeader("X-Roblox-User-Id") long userId,
			@RequestParam(required = false) Long cursor, @RequestParam(defaultValue = "10") int limit) {
		return posts.findByFollowing(userId, cursor, limit);
	}

	@GetMapping(value = "/api/posts/latest-id", params = "tab=ALL")
	Map<String, Long> findLatestId() {
		return Collections.singletonMap("latestId", posts.findLatestId());
	}

	@DeleteMapping("/api/posts/{id}")
	Map<String, Object> delete(@RequestHeader("X-Roblox-User-Id") long userId, @PathVariable("id") long postId) {
		posts.delete(userId, postId);
		return Map.of();
	}

}
