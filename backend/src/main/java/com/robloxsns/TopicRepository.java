package com.robloxsns;

import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class TopicRepository {

	private final JdbcTemplate jdbc;

	TopicRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	Optional<TopicResponse.Topic> findToday() {
		return jdbc.query("SELECT id, title FROM daily_topics WHERE topic_date = (now() AT TIME ZONE 'UTC')::date",
				(rs, row) -> new TopicResponse.Topic(rs.getLong("id"), rs.getString("title"))).stream().findFirst();
	}

	boolean hasStarted(long topicId) {
		return jdbc.queryForObject("""
				SELECT EXISTS (SELECT 1 FROM daily_topics
				    WHERE id = ? AND topic_date <= (now() AT TIME ZONE 'UTC')::date)
				""", Boolean.class, topicId);
	}

}
