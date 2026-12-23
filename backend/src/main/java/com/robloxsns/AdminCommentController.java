package com.robloxsns;

import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class AdminCommentController {

	private final CommentService comments;

	AdminCommentController(CommentService comments) {
		this.comments = comments;
	}

	@PatchMapping("/admin/comments/{id}")
	Map<String, String> unhide(@PathVariable long id, @RequestBody AdminPostRequest request) {
		if (!Boolean.FALSE.equals(request.hidden())) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		comments.unhideAsAdmin(id);
		return Map.of();
	}

	@DeleteMapping("/admin/comments/{id}")
	Map<String, String> delete(@PathVariable long id) {
		comments.deleteAsAdmin(id);
		return Map.of();
	}

}
