package com.robloxsns;

import java.util.List;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
class UserRepository {

	private final JdbcTemplate jdbc;

	UserRepository(JdbcTemplate jdbc) {
		this.jdbc = jdbc;
	}

	String upsert(long userId, String username) {
		return jdbc.queryForObject("""
				INSERT INTO users (roblox_user_id, roblox_username) VALUES (?, ?)
				ON CONFLICT (roblox_user_id) DO UPDATE SET roblox_username = EXCLUDED.roblox_username
				RETURNING handle
				""", String.class, userId, username);
	}

	List<Long> findHiddenUserIds(long userId) {
		return jdbc.queryForList("""
				SELECT blocked_id FROM user_blocks WHERE blocker_id = ?
				UNION
				SELECT blocker_id FROM user_blocks WHERE blocked_id = ?
				""", Long.class, userId, userId);
	}

}
