package com.robloxsns;

import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class ReportRepository {

	private final JdbcTemplate jdbc;

	ReportRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	Optional<Long> lockAuthorOfVisibleOrOwnPost(long postId, long userId) {
		return jdbc.queryForList("""
				SELECT author_id FROM posts WHERE id = ? AND (NOT is_hidden OR author_id = ?) FOR NO KEY UPDATE
				""", Long.class, postId, userId).stream().findFirst();
	}

	void lockPostOfComment(long commentId) {
		jdbc.queryForList("""
				SELECT p.id FROM comments c JOIN posts p ON p.id = c.post_id
				WHERE c.id = ? FOR NO KEY UPDATE OF p
				""", Long.class, commentId);
	}

	Optional<Long> lockAuthorOfVisibleOrOwnComment(long commentId, long userId) {
		return jdbc.queryForList("""
				SELECT author_id FROM comments WHERE id = ? AND (NOT is_hidden OR author_id = ?) FOR NO KEY UPDATE
				""", Long.class, commentId, userId).stream().findFirst();
	}

	Optional<Long> findUserId(long userId) {
		return jdbc.queryForList("SELECT roblox_user_id FROM users WHERE roblox_user_id = ?", Long.class, userId)
			.stream()
			.findFirst();
	}

	boolean insert(long reporterId, ReportRequest request) {
		return jdbc.update("""
				INSERT INTO reports (reporter_id, target_type, target_id, reason) VALUES (?, ?, ?, ?)
				ON CONFLICT (reporter_id, target_type, target_id) DO NOTHING
				""", reporterId, request.targetType(), request.targetId(), request.reason()) == 1;
	}

	int countOpen(String targetType, long targetId) {
		return jdbc.queryForObject(
				"SELECT count(*) FROM reports WHERE target_type = ? AND target_id = ? AND status = 'OPEN'",
				Integer.class, targetType, targetId);
	}

	void hidePost(long postId) {
		jdbc.update("UPDATE posts SET is_hidden = true WHERE id = ?", postId);
	}

	long hideComment(long commentId) {
		return jdbc.queryForObject("UPDATE comments SET is_hidden = true WHERE id = ? RETURNING post_id", Long.class,
				commentId);
	}

}
