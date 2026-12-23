package com.robloxsns;

import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class AdminPostController {

	private final JdbcTemplate jdbc;

	AdminPostController(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	@PatchMapping("/admin/posts/{id}")
	Map<String, String> unhide(@PathVariable long id, @RequestBody AdminPostRequest request) {
		if (!Boolean.FALSE.equals(request.hidden())) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		return requireFound(jdbc.update("UPDATE posts SET is_hidden = false WHERE id = ?", id));
	}

	@DeleteMapping("/admin/posts/{id}")
	Map<String, String> delete(@PathVariable long id) {
		return requireFound(jdbc.update("DELETE FROM posts WHERE id = ?", id));
	}

	private Map<String, String> requireFound(int changedRows) {
		if (changedRows == 0) {
			throw new ApiException(HttpStatus.NOT_FOUND, "NOT_FOUND");
		}
		return Map.of();
	}

}
