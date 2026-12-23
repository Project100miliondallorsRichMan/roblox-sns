package com.robloxsns;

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
class CommentController {

	private final CommentService comments;

	CommentController(CommentService comments) {
		this.comments = comments;
	}

	@PostMapping("/api/posts/{id}/comments")
	Comment create(@RequestHeader("X-Roblox-User-Id") long userId, @PathVariable("id") long postId,
			@RequestBody CommentRequest request) {
		return comments.create(userId, postId, request);
	}

	@GetMapping("/api/posts/{id}/comments")
	CommentPage findByPost(@PathVariable("id") long postId, @RequestParam(required = false) Long cursor,
			@RequestParam(defaultValue = "20") int limit) {
		return comments.findByPost(postId, cursor, limit);
	}

	@DeleteMapping("/api/comments/{id}")
	Map<String, Object> delete(@RequestHeader("X-Roblox-User-Id") long userId, @PathVariable("id") long commentId) {
		comments.delete(userId, commentId);
		return Map.of();
	}

}
