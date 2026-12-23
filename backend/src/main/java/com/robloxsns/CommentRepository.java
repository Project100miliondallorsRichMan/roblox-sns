package com.robloxsns;

import java.time.OffsetDateTime;
import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class CommentRepository {

	private final JdbcTemplate jdbc;

	CommentRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	Optional<Long> lockVisiblePostAuthor(long postId) {
		return jdbc
			.queryForList("SELECT author_id FROM posts WHERE id = ? AND NOT is_hidden FOR NO KEY UPDATE", Long.class,
					postId)
			.stream()
			.findFirst();
	}

	Comment insert(long postId, long authorId, String authorHandle, String content) {
		return jdbc.queryForObject(
				"INSERT INTO comments (post_id, author_id, content) VALUES (?, ?, ?) RETURNING id, created_at",
				(rs, row) -> new Comment(rs.getLong("id"), authorId, authorHandle, content,
						rs.getObject("created_at", OffsetDateTime.class).toEpochSecond()),
				postId, authorId, content);
	}

	void refreshCount(long postId) {
		jdbc.update("""
				UPDATE posts SET comment_count =
				    (SELECT count(*) FROM comments WHERE post_id = posts.id AND NOT is_hidden)
				WHERE id = ?
				""", postId);
	}

}
