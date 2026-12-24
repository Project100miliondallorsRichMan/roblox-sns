package com.robloxsns;

import java.util.List;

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

	List<UserSearchItem> findBlocked(long blockerId, long beforeId, int count) {
		return jdbc.query("""
				SELECT roblox_user_id, handle FROM user_blocks JOIN users ON roblox_user_id = blocked_id
				WHERE blocker_id = ? AND roblox_user_id < ? AND handle IS NOT NULL
				ORDER BY roblox_user_id DESC LIMIT ?
				""", (rs, row) -> new UserSearchItem(rs.getLong("roblox_user_id"), rs.getString("handle")), blockerId,
				beforeId, count);
	}

	void deleteFollowsBetween(long userId, long targetId) {
		jdbc.update("""
				DELETE FROM follows
				WHERE (follower_id = ? AND following_id = ?) OR (follower_id = ? AND following_id = ?)
				""", userId, targetId, targetId, userId);
	}

}
