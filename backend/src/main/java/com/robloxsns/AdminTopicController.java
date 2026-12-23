package com.robloxsns;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.DataClassRowMapper;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@RestController
class AdminTopicController {

	private static final int MAX_TITLE_LENGTH = 100;

	private final JdbcTemplate jdbc;

	AdminTopicController(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	@PostMapping("/admin/topics")
	AdminTopicResponse create(@RequestBody AdminTopicRequest request) {
		if (request.topicDate() == null || request.title() == null) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		String title = request.title().strip();
		if (title.isEmpty() || title.indexOf('\0') >= 0
				|| title.codePointCount(0, title.length()) > MAX_TITLE_LENGTH) {
			throw new ApiException(HttpStatus.BAD_REQUEST, "INVALID_REQUEST");
		}
		return jdbc.query("""
				INSERT INTO daily_topics (topic_date, title) VALUES (?, ?)
				ON CONFLICT (topic_date) DO NOTHING
				RETURNING id, topic_date, title
				""", new DataClassRowMapper<>(AdminTopicResponse.class), request.topicDate(), title)
			.stream()
			.findFirst()
			.orElseThrow(() -> new ApiException(HttpStatus.CONFLICT, "TOPIC_EXISTS"));
	}

}
