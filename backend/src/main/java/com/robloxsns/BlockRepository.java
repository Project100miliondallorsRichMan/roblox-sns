package com.robloxsns;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class BlockRepository {

	private final JdbcTemplate jdbc;

	BlockRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	boolean userExists(long userId) {
		return jdbc.queryForObject("SELECT EXISTS (SELECT 1 FROM users WHERE roblox_user_id = ?)", Boolean.class,
				userId);
	}

	void lockUsers(long userId, long targetId) {
		jdbc.queryForList("""
				SELECT roblox_user_id FROM users WHERE roblox_user_id IN (?, ?)
				ORDER BY roblox_user_id FOR NO KEY UPDATE
				""", Long.class, userId, targetId);
	}

	void insert(long blockerId, long blockedId) {
		jdbc.update("INSERT INTO user_blocks (blocker_id, blocked_id) VALUES (?, ?) ON CONFLICT DO NOTHING", blockerId,
				blockedId);
	}

	void delete(long blockerId, long blockedId) {
		jdbc.update("DELETE FROM user_blocks WHERE blocker_id = ? AND blocked_id = ?", blockerId, blockedId);
	}

	void deleteFollowsBetween(long userId, long targetId) {
		jdbc.update("""
				DELETE FROM follows
				WHERE (follower_id = ? AND following_id = ?) OR (follower_id = ? AND following_id = ?)
				""", userId, targetId, targetId, userId);
	}

}
