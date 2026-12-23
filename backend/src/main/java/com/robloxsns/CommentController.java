package com.robloxsns;

import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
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

}
