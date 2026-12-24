package com.robloxsns;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class ErasureService {

	private final JdbcTemplate jdbc;

	private final UserRepository users;

	ErasureService(JdbcTemplate jdbc, UserRepository users) {
		this.jdbc = jdbc;
		this.users = users;
	}

	@Transactional
	void erase(long userId) {
		users.lockHandleState(userId);
		long[] postIds = lockRelatedPosts(userId);
		deleteReportsAbout(userId);
		jdbc.update("DELETE FROM users WHERE roblox_user_id = ?", userId);
		jdbc.update("""
				UPDATE posts SET like_count = (SELECT count(*) FROM post_likes WHERE post_id = posts.id),
				    comment_count = (SELECT count(*) FROM comments WHERE post_id = posts.id AND NOT is_hidden)
				WHERE id = ANY (?)
				""", postIds);
	}

	private long[] lockRelatedPosts(long userId) {
		return jdbc.queryForList("""
				SELECT id FROM posts
				WHERE author_id = ? OR id IN (SELECT post_id FROM post_likes WHERE user_id = ?)
				    OR id IN (SELECT post_id FROM comments WHERE author_id = ?)
				ORDER BY id FOR UPDATE
				""", Long.class, userId, userId, userId).stream().mapToLong(Long::longValue).toArray();
	}

	private void deleteReportsAbout(long userId) {
		jdbc.update("""
				DELETE FROM reports WHERE (target_type = 'USER' AND target_id = ?)
				    OR (target_type = 'POST' AND target_id IN (SELECT id FROM posts WHERE author_id = ?))
				    OR (target_type = 'COMMENT' AND target_id IN (
				        SELECT c.id FROM comments c JOIN posts p ON p.id = c.post_id
				        WHERE c.author_id = ? OR p.author_id = ?))
				""", userId, userId, userId, userId);
	}

}
