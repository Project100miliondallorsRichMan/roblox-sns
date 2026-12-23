package com.robloxsns;

import java.util.List;
import java.util.Map;

import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class LikeController {

	private final LikeService likes;

	LikeController(LikeService likes) {
		this.likes = likes;
	}

	@PostMapping("/api/likes/batch")
	Map<String, Object> apply(@RequestBody LikeBatchRequest request) {
		likes.apply(request.likes());
		return Map.of();
	}

	@PostMapping("/api/likes/status")
	Map<String, List<LikeKey>> findLiked(@RequestBody LikeStatusRequest request) {
		return Map.of("liked", likes.findLiked(request.items()));
	}

}
