package com.robloxsns;

import java.time.OffsetDateTime;
import java.util.List;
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

	Optional<Long> lockPostOfDeletableComment(long commentId, long userId) {
		return jdbc.queryForList("""
				SELECT p.id FROM comments c JOIN posts p ON p.id = c.post_id
				WHERE c.id = ? AND (c.author_id = ? OR p.author_id = ?)
				FOR NO KEY UPDATE OF p
				""", Long.class, commentId, userId, userId).stream().findFirst();
	}

	Optional<Long> lockPostOfComment(long commentId) {
		return jdbc.queryForList("""
				SELECT p.id FROM comments c JOIN posts p ON p.id = c.post_id
				WHERE c.id = ?
				FOR NO KEY UPDATE OF p
				""", Long.class, commentId).stream().findFirst();
	}

	Comment insert(long postId, long authorId, String authorHandle, String content) {
		return jdbc.queryForObject(
				"INSERT INTO comments (post_id, author_id, content) VALUES (?, ?, ?) RETURNING id, created_at",
				(rs, row) -> new Comment(rs.getLong("id"), authorId, authorHandle, content,
						rs.getObject("created_at", OffsetDateTime.class).toEpochSecond()),
				postId, authorId, content);
	}

	boolean unhide(long commentId) {
		return jdbc.update("UPDATE comments SET is_hidden = false WHERE id = ?", commentId) == 1;
	}

	boolean delete(long commentId) {
		return jdbc.update("DELETE FROM comments WHERE id = ?", commentId) == 1;
	}

	void refreshCount(long postId) {
		jdbc.update("""
				UPDATE posts SET comment_count =
				    (SELECT count(*) FROM comments WHERE post_id = posts.id AND NOT is_hidden)
				WHERE id = ?
				""", postId);
	}

	boolean existsVisiblePost(long postId) {
		return jdbc.queryForObject("SELECT EXISTS (SELECT 1 FROM posts WHERE id = ? AND NOT is_hidden)", Boolean.class,
				postId);
	}

	List<Comment> findByPost(long postId, long beforeId, int count) {
		return jdbc.query("""
				SELECT c.*, u.handle FROM comments c JOIN users u ON u.roblox_user_id = c.author_id
				WHERE c.post_id = ? AND c.id < ? AND NOT c.is_hidden
				ORDER BY c.id DESC LIMIT ?
				""", (rs, row) -> new Comment(rs.getLong("id"), rs.getLong("author_id"), rs.getString("handle"),
				rs.getString("content"), rs.getObject("created_at", OffsetDateTime.class).toEpochSecond()), postId,
				beforeId, count);
	}

}
