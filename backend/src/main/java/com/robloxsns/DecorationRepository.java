package com.robloxsns;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class DecorationRepository {

	private final JdbcTemplate jdbc;

	DecorationRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	int points(long userId) {
		return jdbc.queryForObject("""
				SELECT COALESCE(sum(LEAST(day_points, 20)), 0) FROM (
				    SELECT sum(points) AS day_points FROM (
				        SELECT (p.created_at AT TIME ZONE 'UTC')::date AS day,
				            CASE WHEN bool_or(t.topic_date = (p.created_at AT TIME ZONE 'UTC')::date)
				                THEN 15 ELSE 5 END AS points
				        FROM posts p LEFT JOIN daily_topics t ON t.id = p.topic_id
				        WHERE p.author_id = ? AND NOT p.is_hidden
				        GROUP BY day
				        UNION ALL
				        SELECT (c.created_at AT TIME ZONE 'UTC')::date AS day,
				            LEAST(count(DISTINCT p.author_id), 5) AS points
				        FROM comments c JOIN posts p ON p.id = c.post_id
				        WHERE c.author_id = ? AND NOT c.is_hidden AND p.author_id <> c.author_id
				        GROUP BY day
				    ) activities
				    GROUP BY day
				) days
				""", Integer.class, userId, userId);
	}

}
