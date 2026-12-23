package com.robloxsns;

import java.util.Optional;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class FollowRepository {

	private final JdbcTemplate jdbc;

	FollowRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	Optional<Boolean> findSuspended(long userId) {
		return jdbc.queryForList("SELECT status = 'SUSPENDED' FROM users WHERE roblox_user_id = ?", Boolean.class, userId)
			.stream()
			.findFirst();
	}

	boolean existsWithoutBlock(long followerId, long followingId) {
		return jdbc.queryForObject("""
				SELECT EXISTS (SELECT 1 FROM users WHERE roblox_user_id = ?)
				    AND NOT EXISTS (
				        SELECT 1 FROM user_blocks
				        WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)
				    )
				""", Boolean.class, followingId, followerId, followingId, followingId, followerId);
	}

	void insert(long followerId, long followingId) {
		jdbc.update("INSERT INTO follows (follower_id, following_id) VALUES (?, ?) ON CONFLICT DO NOTHING", followerId,
				followingId);
	}

	void delete(long followerId, long followingId) {
		jdbc.update("DELETE FROM follows WHERE follower_id = ? AND following_id = ?", followerId, followingId);
	}

}
